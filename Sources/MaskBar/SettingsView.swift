import AppKit
import Combine
import SwiftUI
import MaskBarCore

private enum SettingsSection: String, CaseIterable, Identifiable {
    case display
    case rules
    case permissions
    case general

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .display: return "sparkles"
        case .rules: return "square.grid.2x2.fill"
        case .permissions: return "checkmark.shield.fill"
        case .general: return "gearshape.fill"
        }
    }

    var tileColors: [Color] {
        switch self {
        case .display: return Palette.tilePurple
        case .rules: return Palette.tileBlue
        case .permissions: return Palette.tileOrange
        case .general: return Palette.tileGray
        }
    }

    var titleKey: LocalizationKey {
        switch self {
        case .display: return .displayTab
        case .rules: return .aliasesTab
        case .permissions: return .positionTab
        case .general: return .privacyTab
        }
    }
}

/// The sidebar observes selection. Cached page bodies have no dependency on it.
@MainActor private final class Navigation: ObservableObject {
    @Published var section: SettingsSection = .display
}

struct SettingsView: View {
    /// Height of the unified title bar; the traffic lights and page title share this row.
    static let titleBarHeight: CGFloat = 52

    let model: OverlayController
    let loginItem: LoginItemManager
    @State private var navigation = Navigation()
    @State private var relaunchPending = false

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(model: model, navigation: navigation)
            Rectangle().fill(Palette.separator).frame(width: 0.5)
            PageContainer(model: model, loginItem: loginItem, navigation: navigation)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .frame(minWidth: 760, minHeight: 520)
        .disabled(relaunchPending)
        .onReceive(model.$relaunch.map(\.pending).removeDuplicates()) { relaunchPending = $0 }
        .tint(Palette.accent)
    }
}

private struct SettingsSidebar: View {
    let model: OverlayController
    @State private var enabled = false
    @State private var needsPermissionAttention = false
    @State private var status = LocalizedText(.starting)
    @State private var statusTone: StatusTone = .idle
    @ObservedObject var localization = AppLocalization.shared
    @ObservedObject var navigation: Navigation

    private var permissionWarning: some Publisher<Bool, Never> {
        Publishers.CombineLatest3(model.$settings, model.$accessibilityGranted, model.$screenCaptureGranted)
            .map { settings, trusted, capture in
                (settings.positionMode == .automatic && !trusted) || (settings.theme == .matched && !capture)
            }
            .removeDuplicates()
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.6.0"
    }

    private var statusColor: Color {
        switch statusTone {
        case .active: return Palette.success
        case .idle: return Color.secondary.opacity(0.6)
        case .warning: return Palette.warning
        }
    }

    // MARK: - Sidebar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Clears the traffic-light buttons in the unified title bar.
            Color.clear.frame(height: SettingsView.titleBarHeight)

            HStack(spacing: 10) {
                Image(nsImage: AppBranding.appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .shadow(color: Color(nsColor: Palette.rgb(0x281478, 0.25)), radius: 2, y: 1)
                    .accessibilityLabel(localization.text(.appIcon))
                VStack(alignment: .leading, spacing: 1) {
                    Text(AppBranding.name)
                        .font(.system(size: 14, weight: .semibold))
                    Text(localization.text(.taglineShort))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            VStack(spacing: 2) {
                ForEach(SettingsSection.allCases) { section in
                    SidebarRow(
                        title: localization.text(section.titleKey),
                        symbol: section.symbol,
                        colors: section.tileColors,
                        isSelected: navigation.section == section,
                        showBadge: section == .permissions && needsPermissionAttention
                    ) {
                        navigation.section = section
                    }
                }
            }
            .padding(.horizontal, 10)

            Spacer(minLength: 12)

            masterCard
                .padding(.horizontal, 10)
                .padding(.bottom, 10)

            HStack {
                Text(localization.text(.versionLabel, appVersion))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(localization.text(.menuQuit, AppBranding.name)) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .frame(width: 220)
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
        .onReceive(permissionWarning) { needsPermissionAttention = $0 }
        .onReceive(model.$settings.map(\.enabled).removeDuplicates()) { enabled = $0 }
        .onReceive(model.$status) { status = $0 }
        .onReceive(model.$statusTone) { statusTone = $0 }
    }

    /// The single place that shows the master switch and live status.
    private var masterCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(localization.text(.enabled))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Toggle(localization.text(.enabled), isOn: Binding(get: { enabled }, set: { model.settings.enabled = $0 }))
                    .labelsHidden()
                    .toggleStyle(BrandSwitchStyle())
            }
            HStack(alignment: .top, spacing: 4) {
                StatusDot(color: statusColor, halo: statusTone != .idle)
                    .padding(.top, 0.5)
                Text(localization.text(status))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, -3)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Palette.sidebarCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Palette.cardBorder, lineWidth: 0.5))
    }

}

/// Hidden pages retain their controls but have no layout work on each edit.
/// Coalesce changes while hidden and catch up once when the page is selected.
@MainActor private final class PageUpdates: ObservableObject {
    private var subscription: AnyCancellable?
    private var activation: AnyCancellable?
    private var redraw = PreviewRedraw()
    private var stale = false
    var visible = true {
        didSet {
            if visible && stale {
                stale = false
                _ = redraw.flush()
                objectWillChange.send()
            }
        }
    }

    init(model: OverlayController) {
        activation = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.flush() }
        subscription = model.objectWillChange.sink { [weak self, weak model] in
            guard let self, let model else { return }
            guard self.visible else { self.stale = true; return }
            // Layout of the inactive page can compete with the capture callback.
            // Only coalesce redraws. Model changes and panel dismissal stay immediate.
            let deferPreview = !NSApp.isActive && model.settings.enabled
                && model.settings.theme == .matched && model.screenCaptureGranted
            switch self.redraw.change(deferred: deferPreview) {
            case .none: break
            case .now: self.objectWillChange.send()
            case .schedule(let ticket):
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
                    self?.flush(ticket)
                }
            }
        }
    }

    private func flush(_ ticket: UUID? = nil) {
        guard redraw.flush(ticket) else { return }
        if visible { objectWillChange.send() } else { stale = true }
    }
}

/// Create each page on first use. A page keeps its scroll position and controls
/// when hidden, while only the selected page receives focus and accessibility events.
private struct PageContainer: NSViewRepresentable {
    let model: OverlayController
    let loginItem: LoginItemManager
    let navigation: Navigation

    final class Pages: NSView {
        var hosts: [SettingsSection: NSHostingView<SettingsPage>] = [:]
        var current: SettingsSection?
        var subscription: AnyCancellable?
        let recorder = HotkeyRecorder()
    }

    func makeNSView(context: Context) -> Pages {
        let pages = Pages()
        pages.subscription = navigation.$section.sink { [weak pages] selection in
            if let pages { show(selection, in: pages) }
        }
        return pages
    }

    func updateNSView(_ pages: Pages, context: Context) {}

    private func show(_ selection: SettingsSection, in pages: Pages) {
        guard pages.current != selection else { return }
        if let current = pages.current, let previous = pages.hosts[current] {
            if pages.recorder.target != nil { pages.recorder.stop() }
            pages.window?.makeFirstResponder(nil)
            previous.rootView.updates.visible = false
            previous.isHidden = true
        }
        pages.current = selection
        if let host = pages.hosts[selection] {
            host.rootView.updates.visible = true
            host.isHidden = false
        } else {
            let page = SettingsPage(model: model, updates: PageUpdates(model: model),
                                    loginItem: loginItem, recorder: pages.recorder,
                                    section: selection, navigation: navigation)
            let host = NSHostingView(rootView: page)
            host.sizingOptions = []
            host.frame = pages.bounds
            host.autoresizingMask = [.width, .height]
            pages.hosts[selection] = host
            pages.addSubview(host)
        }
    }
}

private struct SettingsPage: View {
    let model: OverlayController
    @ObservedObject var updates: PageUpdates
    private var settings: Binding<OverlaySettings> {
        Binding(get: { model.settings }, set: { model.settings = $0 })
    }
    @ObservedObject var loginItem: LoginItemManager
    @ObservedObject var localization = AppLocalization.shared
    @ObservedObject var appearance = AppAppearance.shared
    let recorder: HotkeyRecorder
    let section: SettingsSection
    let navigation: Navigation
    @State private var contentScrolled = false
    @State private var showDiagnostics = false
    @State private var peekOriginal = false
    @State private var compareOriginal = false
    private var showingOriginal: Bool { peekOriginal || compareOriginal }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(localization.text(section.titleKey))
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.horizontal, 22)
            .frame(height: SettingsView.titleBarHeight)
            .background(Palette.content)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Palette.separator)
                    .frame(height: 0.5)
                    .opacity(contentScrolled ? 1 : 0)
            }
            .zIndex(1)
            if section == .rules {
                VStack(alignment: .leading, spacing: 14) {
                    banners
                    rulesSection
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 22)
                .padding(.top, 4)
                .padding(.bottom, 4)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        banners
                        switch section {
                        case .display: displaySection
                        case .permissions: permissionsSection
                        case .general: generalSection
                        case .rules: EmptyView()
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 4)
                    .padding(.bottom, 22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ScrollPositionReader { scrolled in
                        if contentScrolled != scrolled { contentScrolled = scrolled }
                    })
                }
                .clipped()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.content)
        .ignoresSafeArea()
        .disabled(model.relaunch.pending)
        .tint(Palette.accent)
        .environment(\.locale, Locale(identifier: localization.language.rawValue))
    }

    @ViewBuilder private var banners: some View {
        let obscured = model.statusItemObscured && !model.settings.hideMenuBarIcon && model.settings.hideDockIcon
        let missingScreen = section == .display && model.settings.theme == .matched && !model.screenCaptureGranted
        let missingAccessibility = section == .display
            && model.settings.positionMode == .automatic && !model.accessibilityGranted
        if obscured || missingAccessibility || missingScreen {
            VStack(spacing: 8) {
                if obscured {
                    BannerCard(
                        symbol: "exclamationmark.triangle.fill",
                        message: model.settingsHotkeyRegistered
                            ? localization.text(.menuBarObscuredBanner, model.settings.settingsHotkey.displayString)
                            : localization.text(.obscuredWithoutShortcut),
                        actionTitle: localization.text(.showDockIconAction)
                    ) {
                        model.settings.hideDockIcon = false
                    }
                }
                if missingScreen || missingAccessibility {
                    let message: LocalizationKey = missingScreen && missingAccessibility
                        ? .bothPermissionsMissing : missingScreen ? .screenBannerMissing : .permissionBannerMissing
                    BannerCard(
                        symbol: "hand.raised.fill",
                        message: localization.text(message),
                        actionTitle: localization.text(.openPermissionsAction)
                    ) {
                        navigation.section = .permissions
                    }
                }
            }
        }
    }

    // MARK: - Section 1: Mask & Style

    private var previewApplicationName: String {
        model.previewOriginalTitle ?? (model.lastApplicationName.isEmpty ? "Safari" : model.lastApplicationName)
    }

    private var previewResolution: MaskResolution {
        model.settings.mask(for: model.lastBundleIdentifier.isEmpty ? nil : model.lastBundleIdentifier)
    }

    private var previewMaskText: String? {
        guard model.settings.enabled, !showingOriginal, case .masked(let text) = previewResolution else { return nil }
        return text
    }

    private var previewTag: String {
        if showingOriginal { return localization.text(.previewOriginal) }
        if !model.settings.enabled { return localization.text(.previewPaused) }
        switch previewResolution {
        case .excluded: return localization.text(.previewExcluded)
        case .masked(let text):
            return text.isEmpty ? localization.text(.previewBlank) : localization.text(.previewMaskedAs, text)
        }
    }

    private var waitingForPreviewSample: Bool {
        model.settings.theme == .matched && model.screenCaptureGranted
            && model.previewBackground == nil && !model.previewAllowsFallback
    }

    /// Coordinates in the preview strip are logical screen points, measured
    /// from the top-left of the display containing the real panel.
    private var previewGeometry: (mask: CGRect?, name: CGRect?, clipped: Bool) {
        func local(_ rect: CGRect, on screen: CGRect) -> CGRect {
            CGRect(x: rect.minX - screen.minX, y: screen.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        if model.settings.positionMode == .manual, let screen = NSScreen.screens.first {
            let reserved = screen.frame.maxY - screen.visibleFrame.maxY
            let height = (16...64).contains(reserved) ? reserved : NSStatusBar.system.thickness
            let bounds = model.manualBounds ?? ManualBounds(barHeight: height, name: nil)
            let mask = bounds.mask(settings: model.settings, screen: screen.frame)
            let requested = OverlayGeometry.manualRect(settings: model.settings, screen: screen.frame)
            return (mask.map { local($0, on: screen.frame) }, bounds.name.map { local($0, on: screen.frame) },
                    mask != requested)
        }
        guard let target = model.previewTarget, let display = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == target.displayID
        }) else { return (nil, nil, false) }
        let rect = local(target.rect, on: display.frame)
        return (rect, rect, false)
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(localization.text(.previewSection)) {
                PeekControl(title: localization.text(compareOriginal ? .returnToMask : .previewPeek),
                            onHold: { peekOriginal = $0 }, onActivate: { compareOriginal.toggle() })
                    .fixedSize()
                    .onReceive(navigation.$section) { section in
                        if section != .display && showingOriginal {
                            compareOriginal = false
                            peekOriginal = false
                        }
                    }
            } content: {
                let geometry = previewGeometry
                let example = model.previewItems == nil || (waitingForPreviewSample && previewMaskText != nil)
                MenuBarPreview(
                    applicationName: previewApplicationName,
                    maskText: previewMaskText,
                    settings: model.settings,
                    background: model.previewBackground,
                    target: geometry.mask,
                    measuredName: geometry.name,
                    clipped: geometry.clipped,
                    nativeItems: model.previewItems,
                    menuItems: localization.text(.previewMenuItems).split(separator: " ").map(String.init),
                    tag: example ? previewTag + " · " + localization.text(.previewExample) : previewTag
                )
            }

            SettingsGroup(localization.text(.maskContentSection)) {
                SettingsRow(localization.text(.defaultAlias), subtitle: localization.text(.blankPlaceholder)) {
                    TextField(localization.text(.defaultAlias), text: settings.defaultAlias,
                              prompt: Text(localization.text(.presetBlank)))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: 190)
                }
                RowDivider()
                SettingsRow(localization.text(.quickPresets)) {
                    let presets = ["", localization.text(.presetFinder), localization.text(.presetNotes)]
                    PillSegments(
                        options: [(presets[0], localization.text(.presetBlank)),
                                  (presets[1], presets[1]),
                                  (presets[2], presets[2])],
                        selection: presets.contains(model.settings.defaultAlias) ? model.settings.defaultAlias : nil
                    ) { model.settings.defaultAlias = $0 }
                }
                RowDivider()
                SettingsRow(localization.text(.fontSize)) {
                    HStack(spacing: 10) {
                        BrandSlider(value: settings.fontSize, range: 10...18, step: 1)
                            .accessibilityLabel(localization.text(.fontSize))
                        Text("\(Int(model.settings.fontSize)) pt")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                    .frame(width: 230)
                }
                RowDivider()
                toggleRow(localization.text(.onlyConfigured), subtitle: localization.text(.onlyConfiguredHelp),
                          isOn: settings.onlyMappedApplications)
            }

            SettingsGroup(
                localization.text(.backgroundStyle),
                footer: localization.text(model.settings.theme == .matched ? .blendHelp : .solidHelp)
            ) {
                HStack(spacing: 10) {
                    ForEach(OverlayTheme.allCases, id: \.self) { theme in
                        BackgroundTile(
                            theme: theme,
                            title: backgroundTitle(theme),
                            badge: theme == .matched ? localization.text(.recommendedBadge) : nil,
                            isSelected: model.settings.theme == theme,
                            customBackground: Color(nsColor: .hex(model.settings.backgroundHex) ?? .black),
                            customForeground: Color(nsColor: .hex(model.settings.foregroundHex) ?? .white)
                        ) {
                            model.settings.theme = theme
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 10)

                if model.settings.theme == .matched {
                    RowDivider()
                    SettingsRow(localization.text(.backgroundMatching)) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { blendControls }.fixedSize()
                            VStack(alignment: .trailing, spacing: 6) { blendControls }
                        }
                    }
                    RowDivider()
                    diagnosticsDisclosure
                }

                if model.settings.theme == .custom {
                    RowDivider()
                    colorRow(localization.text(.background), hex: settings.backgroundHex)
                    RowDivider()
                    colorRow(localization.text(.foreground), hex: settings.foregroundHex)
                }
            }

            Footnote(localization.text(.footer))
                .padding(.top, -10)
        }
    }

    @ViewBuilder private var blendControls: some View {
        let hasSample = model.previewBackground != nil && model.screenCaptureGranted
        let waiting = model.blendStatus == LocalizedText(.waitingSample)
        let status = waiting && hasSample ? LocalizedText(.lastSample) : model.blendStatus
        StatusPill(text: localization.text(status),
                   color: hasSample && (waiting || status == LocalizedText(.blending))
                       ? Palette.success : waiting ? .secondary : Palette.warning)
        if !model.screenCaptureGranted {
            Button(localization.text(.allowScreen)) { model.requestScreenCapture() }
                .buttonStyle(BrandButtonStyle(prominent: true))
                .fixedSize()
        }
    }

    private func backgroundTitle(_ theme: OverlayTheme) -> String {
        switch theme {
        case .matched: return localization.text(.automaticBlendShort)
        case .system: return localization.text(.systemColor)
        case .light: return localization.text(.light)
        case .dark: return localization.text(.dark)
        case .custom: return localization.text(.custom)
        }
    }

    private var diagnosticsDisclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) { showDiagnostics.toggle() }
            } label: {
                HStack {
                    Text(localization.text(.diagnosticsTitle)).font(.system(size: 13))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showDiagnostics ? 90 : 0))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(showDiagnostics ? .isSelected : [])

            if showDiagnostics {
                VStack(alignment: .leading, spacing: 8) {
                    Text(localization.text(model.samplingDiagnostics))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.control, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    HStack(spacing: 10) {
                        Button(localization.text(.inspectButton)) { model.requestInspection() }
                            .buttonStyle(BrandButtonStyle())
                            .disabled(!model.screenCaptureGranted || !model.settings.enabled)
                        if !localization.text(model.inspectionStatus).isEmpty {
                            Text(localization.text(model.inspectionStatus))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(localization.text(.inspectionHelp))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
    }

    private func colorRow(_ title: String, hex: Binding<String>) -> some View {
        SettingsRow(title) {
            HStack(spacing: 8) {
                ColorPicker(title, selection: hexColor(hex), supportsOpacity: false)
                    .labelsHidden()
                TextField("HEX", text: hex)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 84)
            }
        }
    }

    // MARK: - Section 2: App Rules

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(localization.text(.quickAddSection)) {
                HStack(spacing: 12) {
                    if model.lastBundleIdentifier.isEmpty {
                        IconTile(symbol: "app.dashed", colors: Palette.tileGray, size: 28)
                    } else {
                        RuleIcon(bundleID: model.lastBundleIdentifier)
                            .frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.lastApplicationName.isEmpty
                             ? localization.text(.switchToConfigure)
                             : localization.text(.lastUsed, model.lastApplicationName))
                            .font(.system(size: 13))
                            .lineLimit(1)
                        if !model.lastApplicationName.isEmpty {
                            Text(localization.text(model.canAddLastApplication ? .quickAddHelp : .ruleExists))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(localization.text(.addApp)) { model.addLastApplication() }
                        .buttonStyle(BrandButtonStyle(prominent: true))
                        .disabled(!model.canAddLastApplication)
                    Button(localization.text(.chooseApp)) { chooseApplication() }
                        .buttonStyle(BrandButtonStyle())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            SettingsGroup(localization.text(.aliasesTab), count: model.settings.rules.count, footer: localization.text(.rulesHelp)) {
                if model.settings.rules.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "app.dashed")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(.tertiary)
                        Text(localization.text(.noAliases))
                            .font(.system(size: 13, weight: .medium))
                        Text(localization.text(.noAliasesHelp))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 30)
                    .padding(.vertical, 30)
                    .frame(maxWidth: .infinity)
                } else {
                    RuleTable(model: model, rules: model.settings.rules, language: localization.language)
                        .frame(minHeight: 48, maxHeight: CGFloat(model.settings.rules.count) * 48)
                }
            }
        }
    }

    // MARK: - Section 3: Permissions & Position

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                SettingsGroup(localization.text(.permissionsSection)) {
                    PermissionRow(
                        symbol: "accessibility",
                        colors: Palette.tileBlue,
                        title: localization.text(.accessibilityPermission),
                        subtitle: localization.text(.accessibilityPermissionHelp),
                        granted: model.accessibilityGranted,
                        action: { model.requestAccessibility() }
                    )
                    RowDivider(inset: 54)
                    PermissionRow(
                        symbol: "rectangle.dashed.badge.record",
                        colors: Palette.tileViolet,
                        title: localization.text(.screenCapturePermission),
                        subtitle: localization.text(.screenCapturePermissionHelp),
                        granted: model.screenCaptureGranted,
                        action: { model.requestScreenCapture() }
                    )
                }
                HStack(alignment: .center, spacing: 12) {
                    Footnote(localization.text(.permissionStaleHint))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(localization.text(model.relaunch.pending ? .relaunchingApp : .relaunchApp)) {
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        model.relaunchApplication()
                    }
                    .buttonStyle(BrandButtonStyle())
                }
                if model.relaunch == .failed {
                    Text(localization.text(.relaunchFailed))
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
            }

            SettingsGroup(
                localization.text(.positioningSection),
                footer: localization.text(model.settings.positionMode == .automatic ? .positionHelp : .manualHelp)
            ) {
                SettingsRow(
                    localization.text(.positionMode),
                    subtitle: localization.text(model.settings.positionMode == .automatic ? .positionAutoHint : .positionManualHint)
                ) {
                    PillSegments(
                        options: [(PositionMode.automatic, localization.text(.positionAutoShort)),
                                  (PositionMode.manual, localization.text(.positionManualShort))],
                        selection: model.settings.positionMode
                    ) { model.settings.positionMode = $0 }
                }

                if model.settings.positionMode == .automatic {
                    RowDivider()
                    SettingsRow(localization.text(.lastRegion)) {
                        Text(localization.text(model.detectedRegion))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    RowDivider()
                    measurement(localization.text(.leftOffset), value: settings.manualX, range: 0...300)
                    RowDivider()
                    measurement(localization.text(.topOffset), value: settings.manualTop, range: 0...16)
                    RowDivider()
                    measurement(localization.text(.width), value: settings.manualWidth, range: 8...500)
                    RowDivider()
                    measurement(localization.text(.height), value: settings.manualHeight, range: 16...48)
                    RowDivider()
                    HStack {
                        Spacer()
                        Button(localization.text(.matchBarHeight)) {
                            guard let screen = NSScreen.screens.first else { return }
                            let reserved = screen.frame.maxY - screen.visibleFrame.maxY
                            model.settings.manualHeight = min(48, max(16, reserved >= 16 ? reserved : NSStatusBar.system.thickness))
                        }
                        .buttonStyle(BrandButtonStyle())
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                }
            }
        }
    }

    // MARK: - Section 4: General & Stealth

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(localization.text(.appearanceSection)) {
                SettingsRow(localization.text(.interfaceAppearance),
                            subtitle: localization.text(.interfaceAppearanceHelp, localization.text(.displayTab))) {
                    HStack(spacing: 12) {
                        ForEach(InterfaceAppearance.allCases, id: \.self) { option in
                            AppearanceThumb(
                                appearance: option,
                                title: appearanceTitle(option),
                                isSelected: appearance.preference == option
                            ) {
                                appearance.preference = option
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            SettingsGroup(localization.text(.stealthSection)) {
                toggleRow(localization.text(.hideDockIcon),
                          subtitle: localization.text(.hideDockIconHelp),
                          isOn: settings.hideDockIcon)
                RowDivider()
                toggleRow(localization.text(.hideMenuBarIcon),
                          subtitle: model.settingsHotkeyRegistered
                              ? localization.text(.hideMenuBarIconHelp, model.settings.settingsHotkey.displayString)
                              : localization.text(.reopenSettingsHint),
                          isOn: settings.hideMenuBarIcon)
            }

            SettingsGroup(localization.text(.shortcutsSection)) {
                toggleRow(localization.text(.globalHotkey),
                          subtitle: localization.text(.globalHotkeyHelp),
                          isOn: settings.hotkeyEnabled)
                if model.settings.hotkeyEnabled {
                    RowDivider()
                    hotkeyRow(
                        localization.text(.recordHotkey),
                        target: .toggle, shortcut: settings.toggleHotkey,
                        defaultShortcut: .defaultToggle,
                        registered: model.hotkeyRegistered,
                        unavailable: localization.text(.hotkeyStatusUnavailable)
                    )
                    RowDivider()
                    hotkeyRow(
                        localization.text(.recordSettingsHotkey),
                        target: .settings, shortcut: settings.settingsHotkey,
                        defaultShortcut: .defaultSettings,
                        registered: model.settingsHotkeyRegistered,
                        unavailable: localization.text(.settingsHotkeyStatusUnavailable)
                    )
                }
            }

            SettingsGroup(localization.text(.systemSection)) {
                toggleRow(localization.text(.launchAtLogin),
                          subtitle: loginItem.lastError.map { localization.text(.launchAtLoginError, $0) }
                              ?? localization.text(.launchAtLoginHelp),
                          subtitleTint: loginItem.lastError == nil ? nil : Palette.warning,
                          isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) }))
                if loginItem.requiresApproval {
                    RowDivider()
                    SettingsRow(localization.text(.launchAtLoginRequiresApproval)) {
                        Button(localization.text(.openLoginItems)) { loginItem.openSystemSettings() }
                            .buttonStyle(BrandButtonStyle())
                    }
                }
                RowDivider()
                SettingsRow(localization.text(.language),
                            subtitle: localization.text(.languageHint, localization.systemLanguage.nativeName)) {
                    Picker(localization.text(.language), selection: $localization.preference) {
                        Text(localization.text(.followSystem)).tag(LanguagePreference.system)
                        ForEach(InterfaceLanguage.allCases, id: \.rawValue) { language in
                            Text(language.nativeName).tag(LanguagePreference(rawValue: language.rawValue)!)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }
        }
    }

    private func appearanceTitle(_ option: InterfaceAppearance) -> String {
        switch option {
        case .system: return localization.text(.systemShort)
        case .light: return localization.text(.light)
        case .dark: return localization.text(.dark)
        }
    }

    // MARK: - Helpers

    private func toggleRow(_ title: String, subtitle: String? = nil, subtitleTint: Color? = nil,
                           isOn: Binding<Bool>) -> some View {
        SettingsRow(title, subtitle: subtitle, subtitleTint: subtitleTint) {
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(BrandSwitchStyle())
        }
    }

    private func hotkeyRow(_ title: String, target: HotkeyRecorder.Target, shortcut: Binding<HotkeyShortcut>, defaultShortcut: HotkeyShortcut,
                           registered: Bool, unavailable: String) -> some View {
        SettingsRow(title, subtitle: registered ? nil : unavailable, subtitleTint: Palette.warning) {
            HStack(spacing: 10) {
                StatusDot(color: registered ? Palette.success : Palette.warning)
                HotkeyRecorderButton(shortcut: shortcut, recordingLabel: localization.text(.recordingHotkey), recorder: recorder, target: target)
                Button(localization.text(.resetHotkey)) { shortcut.wrappedValue = defaultShortcut }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(shortcut.wrappedValue == defaultShortcut ? Color.secondary.opacity(0.5) : Palette.accentText)
                    .disabled(shortcut.wrappedValue == defaultShortcut)
            }
        }
    }

    private func measurement(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        SettingsRow(label) {
            HStack(spacing: 8) {
                BrandSlider(value: value, range: range, step: 1)
                    .frame(width: 165)
                    .accessibilityLabel(label)
                TextField(label, value: value, format: .number.precision(.fractionLength(0)))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .frame(width: 54)
                Text("pt")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityElement(children: .contain)
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.appearance = appearance.nsAppearance
        panel.title = localization.text(.chooseAppTitle)
        panel.prompt = localization.text(.choose)
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let bundle = Bundle(url: url), let identifier = bundle.bundleIdentifier else { return }
        guard model.settings.ruleIndex(identifier) == nil else { return }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        model.settings.rules.append(AliasRule(bundleIdentifier: identifier, applicationName: name, alias: model.settings.defaultAlias, isExcluded: false))
    }

    private func hexColor(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(nsColor: NSColor.hex(hex.wrappedValue) ?? .black) }, set: { color in
            guard let value = NSColor(color).rgbHex else { return }
            hex.wrappedValue = value
        })
    }
}

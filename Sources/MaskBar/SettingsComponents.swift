import AppKit
import SwiftUI
import MaskBarCore

// MARK: - Layout primitives

/// A titled group: section header, a rounded card holding rows, and an
/// optional footnote. Every settings page is composed from these.
struct SettingsGroup<Trailing: View, Content: View>: View {
    private let title: String?
    private let count: Int?
    private let footer: String?
    private let trailing: Trailing
    private let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(_ title: String? = nil, count: Int? = nil, footer: String? = nil,
         @ViewBuilder trailing: () -> Trailing,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.footer = footer
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if title != nil || count != nil || Trailing.self != EmptyView.self {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let title {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    if let count {
                        Text("\(count)")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 8)
                    trailing
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Palette.card)
                        .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.04), radius: 1, y: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Palette.cardBorder, lineWidth: 0.5)
                    .allowsHitTesting(false))
            if let footer, !footer.isEmpty {
                Footnote(footer)
            }
        }
    }
}

extension SettingsGroup where Trailing == EmptyView {
    init(_ title: String? = nil, count: Int? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, count: count, footer: footer, trailing: { EmptyView() }, content: content)
    }
}

/// A 44pt settings row: title with optional subtitle on the left, control on the right.
struct SettingsRow<Accessory: View>: View {
    private let title: String
    private let subtitle: String?
    private let subtitleTint: Color?
    private let accessory: Accessory

    init(_ title: String, subtitle: String? = nil, subtitleTint: Color? = nil,
         @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.subtitleTint = subtitleTint
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if !title.isEmpty {
                    Text(title).font(.system(size: 13))
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(subtitleTint ?? Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            accessory
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
    }
}

struct RowDivider: View {
    var inset: CGFloat = 14
    var body: some View {
        Rectangle()
            .fill(Palette.separator)
            .frame(height: 0.5)
            .padding(.leading, inset)
    }
}

struct Footnote: View {
    private let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }
}

// MARK: - Small visual elements

/// System Settings–style colored rounded square with a white SF Symbol.
struct IconTile: View {
    let symbol: String
    let colors: [Color]
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .strokeBorder(.black.opacity(0.08), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

struct StatusDot: View {
    let color: Color
    var halo = true

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .background(Circle().fill(color.opacity(halo ? 0.22 : 0)).frame(width: 13, height: 13))
            .frame(width: 13, height: 13)
            .accessibilityHidden(true)
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Compact segmented control with a raised selected segment. Used instead of the
/// native segmented picker so every choice in Settings shares one look, and so a
/// value that matches no option (e.g. a typed custom alias) shows nothing selected.
struct PillSegments<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    let selection: Value?
    let onSelect: (Value) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isOn = option.value == selection
                Button { onSelect(option.value) } label: {
                    Text(option.label)
                        .font(.system(size: 12, weight: isOn ? .medium : .regular))
                        .lineLimit(1)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 21)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Palette.segmentOn)
                                    .shadow(color: .black.opacity(0.14), radius: 1, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Palette.control, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .fixedSize()
    }
}

struct PeekControl: NSViewRepresentable {
    let title: String
    let onHold: (Bool) -> Void
    let onActivate: () -> Void

    final class PeekButton: NSButton {
        var onHold: ((Bool) -> Void)?
        var onActivate: (() -> Void)?
        private var trackingMouse = false

        override func mouseDown(with event: NSEvent) {
            trackingMouse = true
            onHold?(true)
            defer { trackingMouse = false; onHold?(false) }
            super.mouseDown(with: event)
        }

        @objc func activateComparison() {
            if !trackingMouse { onActivate?() }
        }
    }

    func makeNSView(context: Context) -> PeekButton {
        let button = PeekButton()
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.contentTintColor = NSColor(Palette.accentText)
        button.target = button
        button.action = #selector(PeekButton.activateComparison)
        return button
    }

    func updateNSView(_ button: PeekButton, context: Context) {
        button.title = title
        button.onHold = onHold
        button.onActivate = onActivate
    }
}

/// Compact 32×19 switch tinted with the brand purple so switches match across
/// all macOS versions and regardless of system accent color or window focus.
struct BrandSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                configuration.isOn.toggle()
            }
        } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(configuration.isOn ? Palette.accent : Palette.switchOff)
                Circle()
                    .fill(Color.white)
                    .frame(width: 15, height: 15)
                    .overlay(Circle().strokeBorder(.black.opacity(0.06), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.24), radius: 1.5, y: 1)
                    .padding(2)
            }
            .frame(width: 32, height: 19)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

/// Crisp 24pt button matching the redesigned settings palette in both light and
/// dark appearances, with brand-purple fill for primary actions.
struct BrandButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        BrandButtonBody(configuration: configuration, prominent: prominent)
    }

    private struct BrandButtonBody: View {
        let configuration: Configuration
        let prominent: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background {
                    if prominent {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Palette.accent)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(hovering && !configuration.isPressed ? 0.08 : 0))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(hovering && !configuration.isPressed ? Palette.buttonHover : Palette.button)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Palette.buttonBorder, lineWidth: 0.5)
                            )
                    }
                }
                .shadow(color: prominent
                        ? Color(nsColor: Palette.rgb(0x281478, 0.28))
                        : (colorScheme == .dark ? .clear : .black.opacity(0.08)),
                        radius: 1, y: 0.5)
                .brightness(configuration.isPressed ? -0.06 : 0)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .onHover { hovering = $0 }
        }
    }
}

/// Smooth tick-free slider with a brand-purple active track and circular thumb.
struct BrandSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1

    private let thumbSize: CGFloat = 17

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    var body: some View {
        GeometryReader { proxy in
            let usable = max(1, proxy.size.width - thumbSize)
            let thumbX = usable * fraction

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.control)
                    .frame(height: 4)
                Capsule()
                    .fill(Palette.accent)
                    .frame(width: thumbX + thumbSize / 2, height: 4)
                Circle()
                    .fill(Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay(Circle().strokeBorder(.black.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                    .offset(x: thumbX)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let clamped = min(usable, max(0, gesture.location.x - thumbSize / 2))
                        let raw = range.lowerBound + Double(clamped / usable) * (range.upperBound - range.lowerBound)
                        let stepped = step > 0 ? (raw / step).rounded() * step : raw
                        let bounded = min(range.upperBound, max(range.lowerBound, stepped))
                        if bounded != value { value = bounded }
                    }
            )
        }
        .frame(height: 20)
        .focusable()
        .onKeyPress(.leftArrow) { value = max(range.lowerBound, value - step); return .handled }
        .onKeyPress(.rightArrow) { value = min(range.upperBound, value + step); return .handled }
        .accessibilityRepresentation { Slider(value: $value, in: range, step: step) }
    }
}

/// Bottom-right triangle, used for split light/dark swatches.
struct DiagonalHalf: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Banner

struct BannerCard: View {
    let symbol: String
    let message: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Palette.warning)
            Text(message)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(actionTitle, action: action)
                .buttonStyle(BrandButtonStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card)
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.warning.opacity(0.11))
        }
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Palette.warning.opacity(0.35), lineWidth: 0.5))
    }
}

// MARK: - Sidebar

/// Observe the actual clip view, including scrollbar and accessibility scrolling.
struct ScrollPositionReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    final class Probe: NSView {
        var onChange: ((Bool) -> Void)?
        weak var clip: NSClipView?
        private var lastValue: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: clip)
            clip = window == nil ? nil : enclosingScrollView?.contentView
            lastValue = nil
            guard let clip else { return }
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(update),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
            update()
        }

        @objc private func update() {
            guard let clip, let document = clip.documentView else { return }
            let scrolled = clip.documentVisibleRect.minY - document.bounds.minY > 2
            guard lastValue != scrolled else { return }
            lastValue = scrolled
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.lastValue == scrolled else { return }
                self.onChange?(scrolled)
            }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: Probe, context: Context) { view.onChange = onChange }
}

struct SidebarBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct SidebarRow: View {
    let title: String
    let symbol: String
    let colors: [Color]
    let isSelected: Bool
    let showBadge: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                IconTile(symbol: symbol, colors: colors)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if showBadge {
                    Circle()
                        .fill(Palette.warning)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().strokeBorder(.white, lineWidth: isSelected ? 1.5 : 0))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Palette.accent : (hovering ? Palette.control : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Live menu bar preview

/// Draws a miniature menu bar over a wallpaper, with the mask applied to the
/// application name exactly as the overlay would (same width, truncation and colors).
struct MenuBarPreview: View {
    let applicationName: String
    /// `nil` shows the original name.
    let maskText: String?
    let settings: OverlaySettings
    let background: MatchedBackground?
    let target: CGRect?
    let measuredName: CGRect?
    let clipped: Bool
    let nativeItems: [PreviewMenuItem]?
    let menuItems: [String]
    let tag: String

    private var isDark: Bool { NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    private var items: [PreviewMenuItem] {
        if let nativeItems { return nativeItems }
        let font = NSFont.menuBarFont(ofSize: 0)
        var x: CGFloat = 0
        return menuItems.map { title in
            let width = ceil((title as NSString).size(withAttributes: [.font: font]).width) + 20
            defer { x += width }
            return PreviewMenuItem(title: title, offset: x, width: width)
        }
    }

    private var originalRect: CGRect {
        if let measuredName { return measuredName }
        let font = NSFont.systemFont(ofSize: 13, weight: .bold)
        let width = ceil((applicationName as NSString).size(withAttributes: [.font: font]).width) + 20
        let screen = NSScreen.screens.first
        let reserved = screen.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 0
        let height = (16...64).contains(reserved) ? reserved : NSStatusBar.system.thickness
        return CGRect(x: 44, y: 0, width: width, height: height)
    }

    var body: some View {
        let original = originalRect
        let mask = target ?? original
        let menus = items
        let height = max(original.maxY, mask.maxY)
        let titleEnd = maskText == nil ? original.maxX : max(original.maxX, mask.maxX)
        let firstMenus = menus.prefix(2).reduce(CGFloat.zero) { max($0, $1.offset) + $1.width }
        let requiredWidth = titleEnd + firstMenus + 6
        let manual = settings.positionMode == .manual && maskText != nil
        let blocked = manual && target == nil
        let warning = manual && (blocked || clipped || measuredName == nil)
        let key: LocalizationKey = blocked ? .manualOutside : measuredName == nil ? .manualMenuWarning : .manualClipped
        let caption = warning ? AppLocalization.shared.text(key) : tag
        let size = blocked ? "—" : "\(Int(mask.width)) × \(Int(mask.height)) pt"
        ZStack(alignment: .topLeading) {
            wallpaper
            GeometryReader { proxy in
                // Keep the real point scale except when an extreme manual offset
                // would push even the first two menus outside the preview.
                let width = max(proxy.size.width, requiredWidth)
                strip(original: original, mask: mask, menus: menus, width: width, warning: warning, blocked: blocked)
                    .frame(width: width, height: height)
                    .scaleEffect(proxy.size.width / width, anchor: .topLeading)
            }
            HStack(spacing: 8) {
                Text(caption)
                    .foregroundStyle(warning ? Palette.warning : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                Text(size)
                    .monospacedDigit()
                    .fixedSize()
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Palette.card.opacity(0.94), in: RoundedRectangle(cornerRadius: 6))
            .padding(.horizontal, 12)
            .offset(y: height + 9)
        }
        .frame(height: height + 42)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(caption + " · " + size)
    }

    private func strip(original: CGRect, mask: CGRect, menus: [PreviewMenuItem], width: CGFloat,
                       warning: Bool, blocked: Bool) -> some View {
        let sample = settings.theme == .matched ? background : nil
        let lightText = sample?.lightText ?? isDark
        // Manual placement cannot move native menus. Show the overlap in situ.
        let maskEnd = maskText == nil || settings.positionMode == .manual ? original.maxX : mask.maxX
        let frames = PreviewMenuItem.positions(menus, nameEnd: original.maxX,
                                                maskEnd: maskEnd, availableWidth: width - 6)
        let end = frames.last?.maxX ?? max(original.maxX, maskEnd)
        return ZStack(alignment: .topLeading) {
            if let sample {
                // Continue the two edge columns outside the captured rectangle.
                // Stretching the entire texture moves its gradient at both seams.
                HStack(spacing: 0) {
                    sampleEdge(sample.image, column: 0)
                        .frame(width: mask.minX)
                    Image(decorative: sample.image, scale: 1).resizable()
                        .frame(width: mask.width)
                    sampleEdge(sample.image, column: sample.image.width - 1)
                }
            } else {
                (isDark ? Color(nsColor: Palette.rgb(0x0A0A14, 0.34)) : .white.opacity(0.52))
            }
            Canvas { context, size in
                let y = floor(original.midY)
                let ink: Color = lightText ? .white : .black
                let logo = Text(Image(systemName: "applelogo")).font(.system(size: 16)).foregroundColor(ink)
                context.draw(logo, at: CGPoint(x: original.minX - 17, y: y))
                let title = Text(verbatim: applicationName).font(.system(size: 13, weight: .bold)).foregroundColor(ink)
                context.draw(title, at: CGPoint(x: original.midX, y: y))
                for (menu, frame) in zip(menus, frames) {
                    let label = context.resolve(Text(verbatim: menu.title).font(.system(size: 13)).foregroundColor(ink))
                    let textWidth = label.measure(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: size.height)).width
                    guard textWidth <= frame.width else { break }
                    let leading = frame.minX + floor((frame.width - textWidth) / 2)
                    context.draw(label, at: CGPoint(x: leading, y: y), anchor: .leading)
                }
                // Status symbols yield to application menus in a small window.
                if size.width - end >= 66 {
                    for (symbol, inset) in [("wifi", 49.0), ("battery.75percent", 22.0)] {
                        let image = Text(Image(systemName: symbol)).font(.system(size: 13)).foregroundColor(ink)
                        context.draw(image, at: CGPoint(x: size.width - inset, y: y))
                    }
                }
            }
            if let maskText, !blocked {
                MaskPreviewView(alias: maskText, settings: settings, background: sample)
                    .frame(width: mask.width, height: mask.height)
                    .overlay { if warning { Rectangle().strokeBorder(Palette.warning, lineWidth: 1) } }
                    .offset(x: mask.minX, y: mask.minY)
            }
        }
    }

    private func sampleEdge(_ image: CGImage, column: Int) -> some View {
        let rect = CGRect(x: column, y: 0, width: 1, height: image.height)
        return Image(decorative: image.cropping(to: rect) ?? image, scale: 1).resizable()
    }

    private var wallpaper: some View {
        ZStack {
            LinearGradient(colors: isDark ? [hex(0x241A44), hex(0x131C38)] : [hex(0xD9C8FF), hex(0xC2D4FF)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [isDark ? hex(0x5A2E9E) : hex(0xE9B6FF), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 320)
            RadialGradient(colors: [isDark ? hex(0x213F8A) : hex(0x9FB8FF), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 360)
        }
    }

    private func hex(_ value: UInt32) -> Color { Color(nsColor: Palette.rgb(value)) }
}

private struct MaskPreviewView: NSViewRepresentable {
    let alias: String
    let settings: OverlaySettings
    let background: MatchedBackground?

    func makeNSView(context: Context) -> NameView { NameView() }

    func updateNSView(_ view: NameView, context: Context) {
        let appearance = NSApp.effectiveAppearance
        guard view.alias != alias || view.settings.theme != settings.theme
                || view.settings.fontSize != settings.fontSize
                || view.settings.backgroundHex != settings.backgroundHex
                || view.settings.foregroundHex != settings.foregroundHex
                || view.matchedBackground?.image !== background?.image || view.appearance !== appearance
        else { return }
        view.appearance = appearance
        view.alias = alias
        view.settings = settings
        view.matchedBackground = background
        view.needsDisplay = true
    }
}

// MARK: - Background style tile

private struct StyleChoice<Sample: View>: View {
    let title: String
    let selected: Bool
    let compact: Bool
    let action: () -> Void
    @ViewBuilder let sample: () -> Sample

    var body: some View {
        let radius: CGFloat = compact ? 7 : 8
        Button(action: action) {
            VStack(spacing: compact ? 5 : 6) {
                sample()
                    .frame(width: compact ? 68 : nil, height: 44)
                    .frame(maxWidth: compact ? nil : .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Palette.cardBorder, lineWidth: 0.5))
                    .shadow(color: compact ? .black.opacity(0.12) : .clear, radius: 1.5, y: 1)
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: radius + 2.5, style: .continuous)
                        .strokeBorder(selected ? Palette.accent : Color.clear, lineWidth: 2))
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.accentText : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct BackgroundTile: View {
    let theme: OverlayTheme
    let title: String
    let badge: String?
    let isSelected: Bool
    let customBackground: Color
    let customForeground: Color
    let action: () -> Void

    var body: some View {
        StyleChoice(title: title, selected: isSelected, compact: false, action: action) { swatch }
    }

    @ViewBuilder private var swatch: some View {
        switch theme {
        case .matched:
            ZStack {
                LinearGradient(colors: [Color(nsColor: Palette.rgb(0xD9B8FF)), Color(nsColor: Palette.rgb(0xA9C0FF))],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                sample(Color(nsColor: Palette.rgb(0x1D1440)))
                if let badge {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Color(nsColor: Palette.rgb(0x5342B7)))
                        .padding(5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .help(badge)
                }
            }
        case .system:
            ZStack {
                Palette.overlayLight
                DiagonalHalf().fill(Palette.overlayDark)
            }
        case .light:
            ZStack { Palette.overlayLight; sample(.black) }
        case .dark:
            ZStack { Palette.overlayDark; sample(.white) }
        case .custom:
            ZStack { customBackground; sample(customForeground) }
        }
    }

    private func sample(_ color: Color) -> some View {
        Text("Aa").font(.system(size: 13, weight: .bold)).foregroundStyle(color)
    }
}

// MARK: - Interface appearance thumbnail

struct AppearanceThumb: View {
    let appearance: InterfaceAppearance
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        StyleChoice(title: title, selected: isSelected, compact: true, action: action) { thumbnail }
    }

    @ViewBuilder private var thumbnail: some View {
        switch appearance {
        case .system:
            ZStack {
                MiniWindow(dark: false)
                MiniWindow(dark: true).clipShape(DiagonalHalf())
            }
        case .light: MiniWindow(dark: false)
        case .dark: MiniWindow(dark: true)
        }
    }
}

private struct MiniWindow: View {
    let dark: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: dark ? [color(0x3C2470), color(0x14204A)] : [color(0xE7DCFF), color(0xCFDCFF)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 0) {
                Rectangle().fill(dark ? color(0x38363F) : color(0xECEBF1)).frame(width: 15)
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(dark ? color(0x8F7CFF) : color(0x6B4FE0)).frame(width: 22, height: 4)
                    Capsule().fill((dark ? Color.white : Color.black).opacity(0.25)).frame(width: 16, height: 3)
                }
                .padding(5)
                Spacer(minLength: 0)
            }
            .background(dark ? color(0x2A2A2E) : .white)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous))
            .padding([.top, .horizontal], 8)
        }
    }

    private func color(_ value: UInt32) -> Color { Color(nsColor: Palette.rgb(value)) }
}

// MARK: - Permission row

struct PermissionRow: View {
    let symbol: String
    let colors: [Color]
    let title: String
    let subtitle: String
    let granted: Bool
    @ObservedObject private var localization = AppLocalization.shared
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, colors: colors, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusPill(text: localization.text(granted ? .granted : .notGranted),
                       color: granted ? Palette.success : Palette.warning)
            Button(localization.text(granted ? .openSettingsShort : .grantShort), action: action)
                .buttonStyle(BrandButtonStyle(prominent: !granted))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 50)
    }
}

// MARK: - App rule row

/// Resolve icons only after a visible row appears. Cache generic icons for
/// uninstalled apps too, so scrolling back never repeats a failed lookup.
@MainActor enum RuleIcons {
    static let fallback = NSWorkspace.shared.icon(for: .applicationBundle)
    private static let cache = NSCache<NSString, NSImage>()

    static func cached(_ id: String) -> NSImage? { cache.object(forKey: id as NSString) }

    static func resolve(_ id: String) async -> NSImage {
        if let image = cached(id) { return image }
        let url = await Task.detached(priority: .utility) {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        }.value
        guard !Task.isCancelled else { return fallback }
        let image = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? fallback
        cache.setObject(image, forKey: id as NSString)
        return image
    }
}

struct RuleIcon: View {
    let bundleID: String
    @State private var resolved: NSImage?

    var body: some View {
        Image(nsImage: resolved ?? RuleIcons.fallback)
            .resizable()
            .interpolation(.high)
            .task(id: bundleID) {
                resolved = RuleIcons.cached(bundleID)
                let image = await RuleIcons.resolve(bundleID)
                if !Task.isCancelled { resolved = image }
            }
    }
}

// MARK: - Hotkey recorder

struct HotkeyRecorderButton: View {
    @Binding var shortcut: HotkeyShortcut
    let recordingLabel: String
    @ObservedObject var recorder: HotkeyRecorder
    let target: HotkeyRecorder.Target
    private var isRecording: Bool { recorder.target == target }

    private var parts: [String] {
        var parts: [String] = []
        if shortcut.control { parts.append("⌃") }
        if shortcut.option { parts.append("⌥") }
        if shortcut.shift { parts.append("⇧") }
        if shortcut.command { parts.append("⌘") }
        parts.append(HotkeyShortcut.keyLabels[shortcut.keyCode] ?? "#\(shortcut.keyCode)")
        return parts
    }

    var body: some View {
        Button {
            if isRecording { recorder.stop() } else { recorder.start(target) { shortcut = $0 } }
        } label: {
            if isRecording {
                Text(recordingLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.accentText)
                    .padding(.horizontal, 10)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: 23)
                    .background(Palette.accentSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Palette.accent, lineWidth: 1))
            } else {
                HStack(spacing: 3) {
                    ForEach(parts.indices, id: \.self) { index in
                        Text(parts[index])
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, parts[index].count > 1 ? 5 : 0)
                            .frame(minWidth: 21, minHeight: 21)
                            .background(Palette.keycap, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Palette.keycapBorder, lineWidth: 0.5))
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? recordingLabel : shortcut.displayString)
        .onDisappear { if isRecording { recorder.stop() } }
    }

}

@MainActor
final class HotkeyRecorder: ObservableObject {
    typealias Target = HotkeyRecording.Row
    @Published private var session = HotkeyRecording()
    var target: Target? { session.current?.row }
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?

    func start(_ target: Target, assign: @escaping (HotkeyShortcut) -> Void) {
        stop()
        guard let window = NSApp.keyWindow else { return }
        let ticket = session.start(target)
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.session.current == ticket { self?.stop() } }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self, self.session.current == ticket, let window, NSApp.keyWindow === window,
                  event.window == nil || event.window === window else { return event }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.keyCode == 53 && flags.isEmpty {
                self.stop()
                return nil
            }
            let candidate = HotkeyShortcut(
                keyCode: UInt32(event.keyCode),
                command: flags.contains(.command),
                option: flags.contains(.option),
                control: flags.contains(.control),
                shift: flags.contains(.shift)
            )
            guard self.session.finish(ticket, with: candidate) == target else { return nil }
            self.stop()
            assign(candidate)
            return nil
        }
    }

    func stop() {
        if session.current != nil { session.cancel() }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

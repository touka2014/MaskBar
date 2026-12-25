import AppKit
import QuartzCore
import MaskBarCore

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Above the menu bar, below pop-up menus and system shielding windows.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        hasShadow = false
        isOpaque = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = NameView()
        contentView?.setAccessibilityElement(false)
    }

    func present(rect: CGRect, alias: String, settings: OverlaySettings,
                 background: MatchedBackground?, allowSolidFallback: Bool) {
        guard let nameView = contentView as? NameView else { return }
        guard SamplingRecovery.canPresent(theme: settings.theme, hasSample: background != nil, fallback: allowSolidFallback) else {
            dismiss()
            return
        }
        if isVisible, frame == rect, nameView.alias == alias, nameView.settings == settings,
           nameView.matchedBackground?.image === background?.image,
           nameView.matchedBackground?.lightText == background?.lightText { return }
        nameView.matchedBackground = background
        nameView.alias = alias
        nameView.settings = settings
        if frame != rect { setFrame(rect, display: false) }
        nameView.needsDisplay = true
        backgroundColor = nameView.colors.background
        // Populate the window's backing store before its first on-screen frame.
        displayIfNeeded()
        if !isVisible { orderFrontRegardless() }
    }

    func dismiss() {
        let view = contentView as? NameView
        if isVisible {
            orderOut(nil)
            // Submit removal before synchronous permission probes can hold the
            // main thread. Do not flush hidden windows or steady-state redraws.
            if view?.matchedBackground != nil { CATransaction.flush() }
        }
        view?.matchedBackground = nil
    }
}

final class NameView: NSView {
    var alias = ""
    var settings = OverlaySettings()
    var matchedBackground: MatchedBackground?
    override var isOpaque: Bool { true }

    var colors: (background: NSColor, foreground: NSColor) {
        if settings.theme == .matched, let background = matchedBackground {
            return (.clear, background.lightText ? .white : .black)
        }
        switch settings.theme {
        case .light: return (NSColor(srgbRed: 0.94, green: 0.94, blue: 0.95, alpha: 1), .black)
        case .dark: return (NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1), .white)
        case .custom: return (.hex(settings.backgroundHex) ?? .black, .hex(settings.foregroundHex) ?? .white)
        case .system, .matched:
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return dark
                ? (NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1), .white)
                : (NSColor(srgbRed: 0.94, green: 0.94, blue: 0.95, alpha: 1), .black)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = colors
        palette.background.setFill()
        bounds.fill()
        if settings.theme == .matched, let background = matchedBackground {
            NSImage(cgImage: background.image, size: bounds.size).draw(in: bounds, from: .zero, operation: .copy, fraction: 1)
        }
        // An empty alias intentionally erases the original app title cleanly.
        guard !alias.isEmpty, bounds.width > 20 else { return }
        let font = NSFont.systemFont(ofSize: min(max(settings.fontSize, 10), 18), weight: .bold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byTruncatingTail
        let height = ceil(font.ascender - font.descender)
        let textRect = NSRect(x: 10, y: floor((bounds.height - height) / 2), width: max(0, bounds.width - 20), height: height + 1)
        (alias as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
            .font: font, .foregroundColor: palette.foreground, .paragraphStyle: paragraph
        ])
    }
}

extension NSColor {
    var rgbHex: String? {
        guard let rgb = usingColorSpace(.sRGB) else { return nil }
        let components = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
        guard components.allSatisfy(\.isFinite) else { return nil }
        return components.map { String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded())) }.joined()
    }

    static func hex(_ string: String) -> NSColor? {
        let hex = string.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard hex.utf8.count == 6, hex.allSatisfy(\.isHexDigit), let value = UInt32(hex, radix: 16) else { return nil }
        return NSColor(srgbRed: Double((value >> 16) & 255) / 255,
                       green: Double((value >> 8) & 255) / 255,
                       blue: Double(value & 255) / 255, alpha: 1)
    }
}

import AppKit
import SwiftUI

/// Semantic colors for the Settings interface. Every token resolves to a
/// separately tuned light and dark value, so the UI adapts to the window's
/// effective appearance without any per-view color-scheme branching.
enum Palette {
    // Brand tint (derived from the app icon's indigo/violet gradient).
    static let accent = dynamic(light: rgb(0x6B4FE0), dark: rgb(0x7058EA))
    static let accentText = dynamic(light: rgb(0x5B3FD6), dark: rgb(0xB3A5FF))
    static let accentSoft = dynamic(light: rgb(0x6B4FE0, 0.12), dark: rgb(0x9D8CFF, 0.18))

    // Surfaces.
    static let content = dynamic(light: rgb(0xF5F5F7), dark: rgb(0x1D1D20))
    static let card = dynamic(light: rgb(0xFFFFFF), dark: rgb(0x2A2A2E))
    static let cardBorder = dynamic(light: rgb(0x000000, 0.07), dark: rgb(0xFFFFFF, 0.07))
    static let separator = dynamic(light: rgb(0x000000, 0.075), dark: rgb(0xFFFFFF, 0.075))
    static let sidebarCard = dynamic(light: rgb(0xFFFFFF, 0.62), dark: rgb(0xFFFFFF, 0.06))
    static let control = dynamic(light: rgb(0x000000, 0.055), dark: rgb(0xFFFFFF, 0.075))
    static let segmentOn = dynamic(light: rgb(0xFFFFFF), dark: rgb(0xFFFFFF, 0.17))
    static let switchOff = dynamic(light: rgb(0x000000, 0.13), dark: rgb(0xFFFFFF, 0.16))
    static let button = dynamic(light: rgb(0xFFFFFF), dark: rgb(0xFFFFFF, 0.10))
    static let buttonHover = dynamic(light: rgb(0xF6F6F9), dark: rgb(0xFFFFFF, 0.15))
    static let buttonBorder = dynamic(light: rgb(0x000000, 0.14), dark: rgb(0xFFFFFF, 0.08))
    static let keycap = dynamic(light: rgb(0xF3F3F5), dark: rgb(0xFFFFFF, 0.09))
    static let keycapBorder = dynamic(light: rgb(0x000000, 0.14), dark: rgb(0xFFFFFF, 0.08))

    // Status.
    static let success = dynamic(light: rgb(0x1E9E4A), dark: rgb(0x32D74B))
    static let warning = dynamic(light: rgb(0xD4760A), dark: rgb(0xFF9F0A))
    static let danger = dynamic(light: rgb(0xE5484D), dark: rgb(0xFF6369))

    // Sidebar / permission icon tiles (top → bottom gradients).
    static let tilePurple = [Color(nsColor: rgb(0x9B7BFF)), Color(nsColor: rgb(0x6B4FE0))]
    static let tileBlue = [Color(nsColor: rgb(0x5AA8FF)), Color(nsColor: rgb(0x2F7CF6))]
    static let tileOrange = [Color(nsColor: rgb(0xFFB340)), Color(nsColor: rgb(0xF5880C))]
    static let tileGray = [Color(nsColor: rgb(0xA5A5AD)), Color(nsColor: rgb(0x7C7C85))]
    static let tileViolet = [Color(nsColor: rgb(0xB48CFF)), Color(nsColor: rgb(0x7A4FE8))]

    // Fixed overlay colors, kept identical to `NameView` so previews are faithful.
    static let overlayLight = Color(nsColor: NSColor(srgbRed: 0.94, green: 0.94, blue: 0.95, alpha: 1))
    static let overlayDark = Color(nsColor: NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1))

    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha)
    }

    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}

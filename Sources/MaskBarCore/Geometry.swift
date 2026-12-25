import Foundation
import CoreGraphics

/// The WindowServer strip constrains vertical placement even without AX.
/// A measured name adds a hard horizontal boundary without changing the sliders.
public struct ManualBounds: Equatable {
    public let barHeight: CGFloat
    public let name: CGRect?
    public init(barHeight: CGFloat, name: CGRect?) {
        self.barHeight = barHeight
        self.name = name
    }

    public func mask(settings: OverlaySettings, screen: CGRect) -> CGRect? {
        guard (16...64).contains(barHeight), barHeight <= screen.size.height else { return nil }
        let strip = CGRect(x: screen.minX, y: screen.maxY - barHeight, width: screen.size.width, height: barHeight)
        let requested = OverlayGeometry.manualRect(settings: settings, screen: strip)
        guard OverlayGeometry.isNameRegion(requested, on: screen) else { return nil }
        guard let name else { return requested }
        guard OverlayGeometry.isNameRegion(name, on: screen) else { return nil }
        let clipped = requested.intersection(name)
        return OverlayGeometry.isNameRegion(clipped, on: screen) ? clipped : nil
    }
}

public enum OverlayGeometry {
    /// AX uses a top-left origin on the primary display. AppKit uses bottom-left.
    /// Flip around the primary display, never around the target display's height.
    public static func cocoaRect(fromAX rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Refuse stale/off-screen AX geometry instead of covering another control.
    public static func isNameRegion(_ rect: CGRect, on screen: CGRect) -> Bool {
        guard [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite),
              [screen.origin.x, screen.origin.y, screen.width, screen.height].allSatisfy(\.isFinite),
              rect.size.width > 0, rect.size.height > 0, screen.size.width > 0, screen.size.height > 0,
              rect.width >= 8, rect.width <= 500,
              rect.height >= 16, rect.height <= 64,
              rect.minX >= screen.minX, rect.maxX <= screen.maxX,
              rect.minY >= screen.minY, rect.maxY <= screen.maxY,
              screen.maxY - rect.maxY <= 16 else { return false }
        return true
    }

    /// Full-width inspection is allowed only in the top strip reserved by macOS.
    /// Manual offsets may position a narrow overlay, but cannot enlarge this strip.
    public static func inspectionStrip(for name: CGRect, screen: CGRect, visibleFrame: CGRect) -> CGRect? {
        guard isNameRegion(name, on: screen), !visibleFrame.isEmpty, screen.contains(visibleFrame) else { return nil }
        let height = screen.maxY - visibleFrame.maxY
        guard (16...64).contains(height) else { return nil }
        let strip = CGRect(x: screen.minX, y: visibleFrame.maxY, width: screen.width, height: height)
        return strip.contains(name) ? strip : nil
    }

    public static func manualRect(settings: OverlaySettings, screen: CGRect) -> CGRect {
        guard [screen.origin.x, screen.origin.y, screen.width, screen.height].allSatisfy(\.isFinite),
              screen.size.width >= 8, screen.size.height >= 16 else { return .zero }
        let x = min(max(settings.manualX.isFinite ? settings.manualX : 52, 0), max(0, screen.width - 8))
        let width = min(max(settings.manualWidth.isFinite ? settings.manualWidth : 100, 8), min(500, screen.width - x))
        let top = min(max(settings.manualTop.isFinite ? settings.manualTop : 0, 0), min(16, screen.height - 16))
        let height = min(max(settings.manualHeight.isFinite ? settings.manualHeight : 24, 16), min(48, screen.height - top))
        return CGRect(x: screen.minX + x, y: screen.maxY - top - height, width: width, height: height)
    }
}

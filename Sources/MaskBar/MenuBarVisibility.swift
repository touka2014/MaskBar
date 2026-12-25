import AppKit
import MaskBarCore

enum MenuBarVisibility {
    static func isVisible(on displayID: CGDirectDisplayID) -> Bool {
        visibleHeight(on: displayID) != nil
    }

    static func visibleHeight(on displayID: CGDirectDisplayID) -> CGFloat? {
        guard NSMenu.menuBarVisible(), displayID != kCGNullDirectDisplay,
              let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        var bars: [CGRect] = []
        var items: [CGRect] = []
        for window in windows {
            guard let level = window[kCGWindowLayer as String] as? Int,
                  level == menuLevel || level == statusLevel,
                  let alpha = window[kCGWindowAlpha as String] as? Double, alpha > 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
            if level == menuLevel { bars.append(frame) } else { items.append(frame) }
        }
        return MenuBarLayout.visibleBar(on: CGDisplayBounds(displayID), bars: bars, statusItems: items)?.height
    }
}

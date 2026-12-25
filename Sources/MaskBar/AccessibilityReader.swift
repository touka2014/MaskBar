import AppKit
import ApplicationServices
import MaskBarCore

struct MenuRegion {
    let rect: CGRect
    let originalTitle: String
}

enum AccessibilityReader {
    // Setting the timeout on the system-wide element applies process-wide once.
    private static let configureTimeoutOnce: Void = {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.12)
    }()

    private static func menuChildren(pid: pid_t) -> [AXUIElement]? {
        _ = configureTimeoutOnce
        let app = AXUIElementCreateApplication(pid)
        guard let rawBar = attribute(app, kAXMenuBarAttribute),
              CFGetTypeID(rawBar) == AXUIElementGetTypeID() else { return nil }
        let bar = rawBar as! AXUIElement
        if (attribute(bar, kAXHiddenAttribute) as? Bool) == true { return nil }
        return attribute(bar, kAXChildrenAttribute) as? [AXUIElement]
    }

    static func readMenuRegion(pid: pid_t, readTitle: Bool = true) -> MenuRegion? {
        guard let children = menuChildren(pid: pid) else { return nil }
        // Preserve unreadable slots. Filtering them could promote File to the name.
        let items = children.prefix(3).enumerated().map { index, child in
            menuItem(child, readTitle: readTitle && index == 1)
        }
        let frames = items.map { $0?.rect }
        guard let index = MenuBarLayout.nameIndex(in: frames), let name = items[index] else { return nil }
        if readTitle { return name }
        guard let safe = MenuBarLayout.manualName(in: frames) else { return nil }
        return MenuRegion(rect: safe, originalTitle: "")
    }

    // Read only neighboring top-level labels, after placement has completed.
    static func previewItems(pid: pid_t, name: MenuRegion) -> [PreviewMenuItem]? {
        guard let children = menuChildren(pid: pid), children.count >= 2,
              let current = menuItem(children[1], readTitle: true),
              current.rect == name.rect, current.originalTitle == name.originalTitle else { return nil }
        var items: [PreviewMenuItem] = []
        var end = name.rect.maxX
        for child in children.dropFirst(2).prefix(8) {
            guard let item = menuItem(child, readTitle: true), !item.originalTitle.isEmpty,
                  item.rect.minX >= end - 1, abs(item.rect.minY - name.rect.minY) < 3 else { return nil }
            items.append(PreviewMenuItem(title: item.originalTitle, offset: item.rect.minX - name.rect.maxX,
                                         width: item.rect.width))
            end = item.rect.maxX
        }
        return items
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success ? result : nil
    }

    // One IPC per slot on the normal path. Never request labels in manual mode.
    private static func menuItem(_ element: AXUIElement, readTitle: Bool) -> MenuRegion? {
        var keys = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute]
        if readTitle { keys.append(kAXTitleAttribute) }
        var raw: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(element, keys as CFArray,
                                                            AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
        let values: [AnyObject?]
        if status == .success, let batch = raw as? [AnyObject], batch.count == keys.count {
            values = batch
        } else if status == .notImplemented || status == .attributeUnsupported {
            values = keys.map { attribute(element, $0) }
        } else { return nil }
        guard values[0] as? String == kAXMenuBarItemRole,
              let position = values[1], let size = values[2],
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
              [point.x, point.y, dimensions.width, dimensions.height].allSatisfy(\.isFinite),
              dimensions.width > 0, dimensions.height > 0 else { return nil }
        return MenuRegion(rect: CGRect(origin: point, size: dimensions),
                          originalTitle: readTitle ? values[3] as? String ?? "" : "")
    }
}

import Foundation
import CoreGraphics

public enum MenuBarLayout {
    /// WindowServer can keep a full-width, empty menu-bar window above a
    /// full-screen app. A visible status item on the same strip distinguishes
    /// the drawn menu from that placeholder on a notched display.
    public static func isVisible(on display: CGRect, bars: [CGRect], statusItems: [CGRect]) -> Bool {
        visibleBar(on: display, bars: bars, statusItems: statusItems) != nil
    }

    public static func visibleBar(on display: CGRect, bars: [CGRect], statusItems: [CGRect]) -> CGRect? {
        guard display.size.width > 0, display.size.height > 0 else { return nil }
        return bars.first { bar in
            bar.size.width > 0 && bar.size.height > 0 && abs(bar.minX - display.minX) <= 1 && abs(bar.width - display.width) <= 1
                && abs(bar.minY - display.minY) <= 1 && (16...64).contains(bar.height)
                && statusItems.contains { item in
                    item.size.width > 0 && item.size.height > 0 && item.height <= bar.height + 2
                        && bar.contains(CGPoint(x: item.midX, y: item.midY))
                }
        }
    }

    /// Preserve AX child order and fail closed. Filtering an unreadable child
    /// first could shift File into the application-menu slot.
    public static func nameIndex(in bounds: [CGRect?]) -> Int? {
        let items = Array(bounds.prefix(3))
        guard items.count >= 2, items.allSatisfy({ rect in
            guard let rect else { return false }
            return [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height].allSatisfy(\.isFinite)
                && rect.size.width > 0 && rect.size.height > 0
        }), let apple = items[0], let name = items[1],
              abs(apple.minY - name.minY) <= 2,
              abs(apple.height - name.height) <= 2,
              name.minX >= apple.maxX - 1, name.minX - apple.maxX <= 16,
              name.width <= 500 else { return nil }
        if items.count == 3, let next = items[2], name.maxX > next.minX + 1 { return nil }
        return 1
    }

    // Do not spend the one-point AX alignment tolerance on adjacent controls.
    public static func manualName(in bounds: [CGRect?]) -> CGRect? {
        guard let index = nameIndex(in: bounds), let apple = bounds[0], let name = bounds[index] else { return nil }
        let left = max(apple.maxX, name.minX)
        let right = min(name.maxX, bounds.count > 2 ? bounds[2]?.minX ?? name.maxX : name.maxX)
        guard right - left >= 8 else { return nil }
        return CGRect(x: left, y: name.minY, width: right - left, height: name.height)
    }
}

/// Coalesce background settings redraws without retaining any preview data.
/// New changes never push an existing deadline back. An immediate update or
/// foreground activation consumes the pending change, including its ticket.
public struct PreviewRedraw {
    public enum Action: Equatable { case none, now, schedule(UUID) }
    private var pending: UUID?
    public init() {}

    public mutating func change(deferred: Bool) -> Action {
        guard deferred else { pending = nil; return .now }
        guard pending == nil else { return .none }
        let ticket = UUID()
        pending = ticket
        return .schedule(ticket)
    }

    public mutating func flush(_ ticket: UUID? = nil) -> Bool {
        guard pending != nil, ticket == nil || ticket == pending else { return false }
        pending = nil
        return true
    }
}

/// nil means a failed or pending read. A successful empty menu has no neighbors.
public struct PreviewMenuRefresh {
    private var target: OverlayTarget?
    private var title: String?
    private var pending: UUID?
    private var next: ContinuousClock.Instant?
    private var failures = 0
    public private(set) var items: [PreviewMenuItem]?
    public init() {}

    public mutating func begin(target: OverlayTarget, title: String, at now: ContinuousClock.Instant) -> UUID? {
        if self.target != target || self.title != title {
            self = Self()
            self.target = target
            self.title = title
        }
        guard pending == nil, next.map({ now >= $0 }) ?? true else { return nil }
        pending = UUID()
        return pending
    }

    /// A single AX timeout should not replace good labels with sample menus.
    @discardableResult
    public mutating func finish(_ ticket: UUID, items result: [PreviewMenuItem]?, at now: ContinuousClock.Instant) -> Bool {
        guard pending == ticket else { return false }
        pending = nil
        let previous = items
        if let result {
            items = result
            failures = 0
            next = now + .seconds(2)
        } else {
            failures = min(failures + 1, 4)
            if failures >= 3 { items = nil }
            next = now + .milliseconds(350 << (failures - 1))
        }
        return items != previous
    }
}

/// A top-level menu item in points relative to the end of the app menu.
/// Preserve the native gaps and only show whole items that fit the strip.
public struct PreviewMenuItem: Equatable, Sendable {
    public let title: String
    public let offset: CGFloat
    public let width: CGFloat

    public init(title: String, offset: CGFloat, width: CGFloat) {
        self.title = title
        self.offset = offset
        self.width = width
    }

    public static func positions(_ items: [Self], nameEnd: CGFloat, maskEnd: CGFloat,
                                 availableWidth: CGFloat) -> [CGRect] {
        guard nameEnd.isFinite, maskEnd.isFinite, availableWidth.isFinite else { return [] }
        let origin = max(nameEnd, maskEnd)
        var end = origin
        var result: [CGRect] = []
        for item in items {
            guard item.offset.isFinite else { break }
            let left = max(end, origin + item.offset)
            guard item.width > 0, left + item.width <= availableWidth else { break }
            result.append(CGRect(x: left, y: 0, width: item.width, height: 1))
            end = left + item.width
        }
        return result
    }
}

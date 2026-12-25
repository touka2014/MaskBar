import Foundation
import CoreGraphics

/// Serialize work without making a newer target wait for the next timer tick.
/// A wake-up only requests revalidation, never presentation of a cached target.
public struct OverlayWorkGate {
    private var running: Int?
    private var pending: Int?
    public init() {}

    public mutating func begin(_ generation: Int) -> Bool {
        if let running {
            if running != generation { pending = generation }
            return false
        }
        running = generation
        return true
    }

    public mutating func finish(current: Int) -> Bool {
        defer { running = nil; pending = nil }
        return pending == current
    }
}

/// Geometry can change without an application switch (menu title, display or
/// scale changes). Even A → B → A must invalidate work started at the first A.
public struct OverlayTarget: Equatable {
    public let processID: Int32
    public let displayID: UInt32
    public let rect: CGRect
    public let scale: Double

    public init(processID: Int32, displayID: UInt32, rect: CGRect, scale: Double) {
        self.processID = processID
        self.displayID = displayID
        self.rect = rect
        self.scale = scale
    }
}

public struct OverlayTargetState {
    public private(set) var generation = 0
    public private(set) var target: OverlayTarget?
    public init() {}

    @discardableResult public mutating func activate(_ target: OverlayTarget) -> Bool {
        guard self.target != target else { return false }
        invalidate()
        self.target = target
        return true
    }

    public func accepts(_ stamp: Int, pid: Int32, rect: CGRect) -> Bool {
        generation == stamp && target?.processID == pid && target?.rect == rect
    }

    /// A completion may use only the *current* rule. In particular a change
    /// to a blank alias or an exclusion need not change the target rectangle.
    public func currentAlias(_ stamp: Int, pid: Int32, rect: CGRect, foreground: Int32?,
                             bundleIdentifier: String?, settings: OverlaySettings,
                             sessionActive: Bool, displayAwake: Bool) -> String? {
        guard accepts(stamp, pid: pid, rect: rect), foreground == pid,
              sessionActive, displayAwake, settings.enabled, settings.theme == .matched,
              case .masked(let alias) = settings.mask(for: bundleIdentifier) else { return nil }
        return alias
    }

    public mutating func invalidate() {
        generation += 1
        target = nil
    }
}

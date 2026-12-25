import Foundation

/// Keep just the display references and our own exclusion from the same
/// enumeration. Never carry an application from an old list into a new one.
public struct CaptureSources<Display, Application> {
    public typealias Snapshot = (displays: [Display], overlay: Application)
    private var snapshot: Snapshot?
    private var expires: ContinuousClock.Instant?
    public private(set) var generation = 0

    public init() {}

    public func current(at now: ContinuousClock.Instant) -> Snapshot? {
        guard let expires, now < expires else { return nil }
        return snapshot
    }

    @discardableResult
    public mutating func replace(_ stamp: Int, displays: [Display], overlay: Application?,
                                 at now: ContinuousClock.Instant) -> Bool {
        guard stamp == generation else { return false }
        invalidate()
        guard let overlay else { return false }
        snapshot = (displays, overlay)
        expires = now + .seconds(5)
        return true
    }

    public mutating func invalidate() {
        generation += 1
        snapshot = nil
        expires = nil
    }
}

/// Tracks transient sampling failures and adapts steady-state refresh intervals.
/// Callers must reset this state whenever the target application or geometry changes.
public struct SamplingRecovery: Sendable {
    public private(set) var consecutiveFailures = 0
    public private(set) var consecutiveSuccesses = 0
    public private(set) var lastSuccess: ContinuousClock.Instant?
    private var solidFallbackAt: ContinuousClock.Instant?

    public init() {}

    public static func canPresent(theme: OverlayTheme, hasSample: Bool, fallback: Bool) -> Bool {
        theme != .matched || hasSample || fallback
    }

    /// Record a successful background capture and return the delay until the next
    /// steady-state verification capture. Rapidly settles from immediate capture
    /// to low-frequency maintenance to reduce CPU, WindowServer, and capture overhead.
    @discardableResult
    public mutating func succeeded(at now: ContinuousClock.Instant, changed: Bool = false) -> TimeInterval {
        consecutiveFailures = 0
        consecutiveSuccesses = changed ? 1 : consecutiveSuccesses + 1
        lastSuccess = now
        solidFallbackAt = nil
        switch consecutiveSuccesses {
        case 1: return 1.5
        case 2: return 5.0
        default: return 12.0
        }
    }

    public mutating func failed(at now: ContinuousClock.Instant, permissionGranted: Bool) -> (retryDelay: TimeInterval, keepBackground: Bool) {
        consecutiveFailures += 1
        consecutiveSuccesses = 0
        let delay = min(3, 0.35 * pow(2, Double(min(consecutiveFailures - 1, 4))))
        if !permissionGranted { lastSuccess = nil }
        if solidFallbackAt == nil { solidFallbackAt = (lastSuccess ?? now) + .seconds(5) }
        _ = expireRetainedBackground(at: now)
        return (delay, lastSuccess != nil)
    }

    public func allowsSolidFallback(at now: ContinuousClock.Instant) -> Bool {
        solidFallbackAt.map { now >= $0 } ?? false
    }

    /// Called by the refresh timer even while backing off or waiting for capture.
    public mutating func expireRetainedBackground(at now: ContinuousClock.Instant) -> Bool {
        guard consecutiveFailures > 0, let lastSuccess, now >= lastSuccess + .seconds(5) else { return false }
        self.lastSuccess = nil
        return true
    }
}

import Foundation

/// A callback from a retired monitor must not complete a newer recording,
/// including an A → B → A sequence in the same window.
public struct HotkeyRecording {
    public enum Row: Sendable { case toggle, settings }
    public struct Ticket: Equatable, Sendable {
        public let row: Row
        fileprivate let id = UUID()
    }

    public private(set) var current: Ticket?
    public init() {}

    public mutating func start(_ row: Row) -> Ticket {
        let ticket = Ticket(row: row)
        current = ticket
        return ticket
    }

    public mutating func cancel() { current = nil }

    public mutating func finish(_ ticket: Ticket, with shortcut: HotkeyShortcut) -> Row? {
        guard ticket == current, shortcut.isValid else { return nil }
        cancel()
        return ticket.row
    }
}

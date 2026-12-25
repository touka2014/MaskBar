import Foundation

/// Late captures cannot complete a newer request or reopen a timed-out preview.
public struct InspectionRequestState {
    public struct Request: Equatable {
        public let id: UUID
        public let deadline: ContinuousClock.Instant
    }
    public private(set) var request: Request?
    public init() {}

    @discardableResult public mutating func start(at date: ContinuousClock.Instant) -> Request {
        let request = Request(id: UUID(), deadline: date + .seconds(90))
        self.request = request
        return request
    }

    public func isCurrent(_ request: Request, at date: ContinuousClock.Instant) -> Bool {
        self.request == request && date < request.deadline
    }

    @discardableResult public mutating func expire(at date: ContinuousClock.Instant) -> Bool {
        guard let request, date >= request.deadline else { return false }
        self.request = nil
        return true
    }

    public mutating func cancel() { request = nil }
}

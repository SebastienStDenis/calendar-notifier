import Foundation

public struct OutOfOffice: Equatable, Sendable {
    public var start: Date
    public var end: Date
}

/// Decides when out of office events change the GitHub status. A status set elsewhere always wins.
public struct CalendarStatusSync: Codable, Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case setAway(until: Date)
        case clear
    }

    public var isOn = false {
        didSet {
            turnedOffAt = nil
            lastSeenEnd = nil
        }
    }
    /// The event you were in when you cleared or replaced the app's status is skipped.
    private var turnedOffAt: Date?
    /// Ends the app sent to GitHub, including those that got no answer. They tell its status apart from yours.
    /// `distantFuture` stands for no end, for when you set it by hand outside of events.
    private var sentEnds: [Date] = []
    /// Set while the app's status is on GitHub.
    private var lastSeenEnd: Date?

    public init() {}

    /// While some calendars could not be read, `isComplete` is false and nothing is cleared or shortened.
    public mutating func nextStep(
        status: GitHubStatus?, events: [OutOfOffice], isComplete: Bool, now: Date
    ) -> Step? {
        let isOurs = status.map(isOurs) == true
        guard isOn else {
            if !isOurs { sentEnds = [] }
            return isOurs ? .clear : nil
        }
        if let lastSeenEnd, lastSeenEnd > now, !isOurs { turnedOffAt = now }
        lastSeenEnd = isOurs ? status?.end ?? .distantFuture : nil
        if status == nil { sentEnds = [] }

        let end = Self.awayEnd(events, now: now, turnedOffAt: turnedOffAt)
        guard let status else { return end.map(Step.setAway) }
        guard isOurs, let statusEnd = status.end else { return nil }
        guard let end else { return isComplete ? .clear : nil }
        if Self.isSame(statusEnd, end) || (!isComplete && end < statusEnd) { return nil }
        return .setAway(until: end)
    }

    public mutating func willSetAway(until end: Date?) { sentEnds.append(end ?? .distantFuture) }

    public mutating func didSetAway(until end: Date?) {
        sentEnds = [end ?? .distantFuture]
        lastSeenEnd = end ?? .distantFuture
    }

    public mutating func didClear() {
        sentEnds = []
        lastSeenEnd = nil
    }

    public mutating func willTurnOff(now: Date) { turnedOffAt = now }

    public mutating func willTurnBackOn() { turnedOffAt = nil }

    public func mayHaveStatus(now: Date) -> Bool { sentEnds.contains { $0 > now } }

    public func isOurs(_ status: GitHubStatus) -> Bool {
        status == .away(until: status.end) && sentEnds.contains { Self.isSame($0, status.end ?? .distantFuture) }
    }

    /// Events that touch or overlap count as one.
    public static func awayEnd(_ events: [OutOfOffice], now: Date, turnedOffAt: Date? = nil) -> Date? {
        var end = now
        for event in events.sorted(by: { $0.start < $1.start }) where event.start <= end {
            if let turnedOffAt, event.start <= turnedOffAt, event.end > turnedOffAt { continue }
            end = max(end, event.end)
        }
        return end > now ? end : nil
    }

    private static func isSame(_ first: Date, _ second: Date) -> Bool { abs(first.timeIntervalSince(second)) < 60 }
}

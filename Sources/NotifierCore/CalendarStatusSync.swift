import Foundation

public struct OutOfOffice: Equatable, Sendable {
    public var start: Date
    public var end: Date
}

/// Decides when out of office events change the GitHub status. Busy set elsewhere is left alone.
public struct CalendarStatusSync: Codable, Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case setBusy(until: Date)
        case clear
    }

    /// Whether going out of office sets busy by itself.
    public var isOn = false {
        didSet {
            turnedOffAt = nil
            lastSeenEnd = nil
        }
    }
    /// The event you were in when you turned busy off is skipped.
    private var turnedOffAt: Date?
    /// Ends the app sent to GitHub, including those that got no answer. They tell its status apart from yours.
    private var sentEnds: [Date] = []
    /// Set while you are busy, whoever set it. `distantFuture` stands for no end.
    private var lastSeenEnd: Date?

    public init() {}

    /// While some calendars could not be read, `isComplete` is false and nothing is cleared or shortened.
    public mutating func nextStep(
        status: GitHubStatus?, events: [OutOfOffice], isComplete: Bool, now: Date
    ) -> Step? {
        let isOurs = status.map(isOurs) == true
        if !isOurs { sentEnds = [] }
        let isBusy = status?.isBusy == true
        if let lastSeenEnd, lastSeenEnd > now, !isBusy { turnedOffAt = now }
        lastSeenEnd = isBusy ? status?.end ?? .distantFuture : nil

        let end = Self.busyEnd(events, now: now, turnedOffAt: turnedOffAt)
        guard isBusy else { return isOn ? end.map(Step.setBusy) : nil }
        guard isOurs, let statusEnd = status?.end else { return nil }
        guard let end else { return isComplete ? .clear : nil }
        if Self.isSame(statusEnd, end) || (!isComplete && end < statusEnd) { return nil }
        return .setBusy(until: end)
    }

    public mutating func willSetBusy(until end: Date?) {
        if let end { sentEnds.append(end) }
    }

    public mutating func didSetBusy(until end: Date?) {
        sentEnds = end.map { [$0] } ?? []
        lastSeenEnd = end ?? .distantFuture
    }

    public mutating func didClear() {
        sentEnds = []
        lastSeenEnd = nil
    }

    public mutating func willTurnOff(now: Date) { turnedOffAt = now }

    public mutating func willTurnBackOn() { turnedOffAt = nil }

    /// You are out of office, but only you can set busy.
    public func needsYouToSetBusy(_ events: [OutOfOffice], now: Date) -> Bool {
        Self.busyEnd(events, now: now) != nil
            && (!isOn || Self.busyEnd(events, now: now, turnedOffAt: turnedOffAt) == nil)
    }

    /// Without an end you set it by hand outside of events, and only you turn it off.
    private func isOurs(_ status: GitHubStatus) -> Bool {
        guard let end = status.end, status == .busy(until: end) else { return false }
        return sentEnds.contains { Self.isSame($0, end) }
    }

    /// Events that touch or overlap share one end. The event you turned busy off in is left out.
    public static func busyEnd(_ events: [OutOfOffice], now: Date, turnedOffAt: Date? = nil) -> Date? {
        var end = now
        for event in events.sorted(by: { $0.start < $1.start }) where event.start <= end {
            if let turnedOffAt, event.start <= turnedOffAt, event.end > turnedOffAt { continue }
            end = max(end, event.end)
        }
        return end > now ? end : nil
    }

    private static func isSame(_ first: Date, _ second: Date) -> Bool { abs(first.timeIntervalSince(second)) < 60 }
}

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
        guard isOn else { return nil }
        let isOurs = status.map(isOurs) == true
        if !isOurs { sentEnds = [] }
        let isBusy = status?.isBusy == true
        if let lastSeenEnd, lastSeenEnd > now, !isBusy { turnedOffAt = now }
        lastSeenEnd = isBusy ? status?.end ?? .distantFuture : nil
        if isComplete, Self.busyEnd(events, now: now) == nil { turnedOffAt = nil }

        let end = Self.busyEnd(events, now: now, turnedOffAt: turnedOffAt)
        guard isBusy else { return end.map(Step.setBusy) }
        guard isOurs, let statusEnd = status?.end else { return nil }
        guard let end else { return isComplete ? .clear : nil }
        if Self.isSame(statusEnd, end) || (!isComplete && end < statusEnd) { return nil }
        return .setBusy(until: end)
    }

    public mutating func willSetBusy(until end: Date) {
        sentEnds.append(end)
    }

    public mutating func didSetBusy(until end: Date) {
        sentEnds = [end]
        lastSeenEnd = end
    }

    public mutating func didClear() {
        sentEnds = []
        lastSeenEnd = nil
    }

    /// Outside of an event there is nothing to skip, and an event added later may start in the past.
    public mutating func willTurnOff(_ events: [OutOfOffice], isComplete: Bool, now: Date) {
        turnedOffAt = isComplete && Self.busyEnd(events, now: now) == nil ? nil : now
    }

    public mutating func willTurnBackOn() { turnedOffAt = nil }

    /// You are out of office, but turned busy or the sync off.
    public func needsYouToSetBusy(_ events: [OutOfOffice], now: Date) -> Bool {
        Self.busyEnd(events, now: now) != nil && !wantsBusy(events, now: now)
    }

    /// Doesn't need the status, for when it can't be read.
    public func wantsBusy(_ events: [OutOfOffice], now: Date) -> Bool {
        isOn && Self.busyEnd(events, now: now, turnedOffAt: turnedOffAt) != nil
    }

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

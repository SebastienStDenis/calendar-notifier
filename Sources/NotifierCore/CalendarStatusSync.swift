import Foundation

public struct OutOfOffice: Equatable, Sendable {
    public var id: String
    public var start: Date
    public var end: Date
}

/// Decides when out of office events change the GitHub status. What you set or clear yourself always wins.
public struct CalendarStatusSync: Codable, Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case setAway(until: Date)
        case clear
    }

    public var isOn = true
    /// Events during which you turned busy off.
    private var skipped: Set<String> = []
    /// Ends the app sent to GitHub, including those that got no answer. They tell its status apart from yours.
    private var sentEnds: [Date] = []
    private var lastSeen: GitHubStatus?

    public init() {}

    /// While some calendars could not be read, `isComplete` is false and nothing is cleared.
    public mutating func nextStep(
        status: GitHubStatus?, events: [OutOfOffice], isComplete: Bool, now: Date
    ) -> Step? {
        if let lastSeen, lastSeen.isBusy, lastSeen.end ?? .distantFuture > now, status?.isBusy != true {
            skipCurrent(events, now: now)
        }
        lastSeen = status
        if status == nil { sentEnds = [] }
        if isComplete { skipped.formIntersection(events.map(\.id)) }
        guard isOn else { return nil }

        let end = awayEnd(events, now: now)
        guard let status else { return end.map(Step.setAway) }
        guard isOurs(status), let statusEnd = status.end else { return nil }
        guard let end else { return isComplete ? .clear : nil }
        return Self.isSame(statusEnd, end) ? nil : .setAway(until: end)
    }

    public mutating func willSetAway(until end: Date) { sentEnds.append(end) }

    public mutating func didSetAway(until end: Date?) {
        sentEnds = end.map { [$0] } ?? []
        lastSeen = .away(until: end)
    }

    public mutating func didClear() {
        sentEnds = []
        lastSeen = nil
    }

    public mutating func skipCurrent(_ events: [OutOfOffice], now: Date) {
        skipped.formUnion(events.filter { $0.start <= now && $0.end > now }.map(\.id))
    }

    public func isOurs(_ status: GitHubStatus) -> Bool {
        guard let end = status.end else { return false }
        return status == .away(until: end) && sentEnds.contains { Self.isSame($0, end) }
    }

    /// Events that touch or overlap count as one.
    private func awayEnd(_ events: [OutOfOffice], now: Date) -> Date? {
        var end = now
        for event in events.sorted(by: { $0.start < $1.start }) where event.start <= end && !skipped.contains(event.id) {
            end = max(end, event.end)
        }
        return end > now ? end : nil
    }

    private static func isSame(_ first: Date, _ second: Date) -> Bool { abs(first.timeIntervalSince(second)) < 60 }
}

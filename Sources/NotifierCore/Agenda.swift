import Foundation

/// An event on a calendar that is turned on.
public struct UpcomingEvent: Equatable, Sendable, Identifiable {
    public var event: GoogleEvent
    /// The email address of the account it is on.
    public var account: String
    public var start: Date
    public var end: Date
    /// Whether it takes whole days, even if it has times.
    public var isAllDay: Bool
    /// The calendar's color.
    public var color: String?

    /// Leaves out canceled and declined events, which calendar apps hide.
    public init?(_ event: GoogleEvent, account: String, color: String?, emails: Set<String>) {
        guard let start = event.start?.date, let end = event.end?.date, end > start,
              !event.isCancelled, event.eventType != "workingLocation", !event.isDeclined(by: emails) else { return nil }
        self.event = event
        self.account = account
        self.start = start
        self.end = end
        isAllDay = event.start?.isAllDay == true || end.timeIntervalSince(start) >= 86_400
        self.color = color
    }

    /// The same event has the same id on every calendar.
    public var id: String { "\(event.iCalUID ?? event.id) \(start.timeIntervalSince1970)" }

    public var title: String { event.title }

    public func isHappening(at now: Date) -> Bool { start <= now && end > now }

    /// It is happening or about to, so this is the time to join.
    public func isJoinable(at now: Date) -> Bool { start.timeIntervalSince(now) <= 600 && end > now }

    /// When it is, for its card.
    public func detail(at now: Date) -> String {
        if isHappening(at: now) {
            let left = Self.minutes(from: now, to: end).map { " · \($0) min left" }
            return "Until \(Self.time(end))" + (left ?? "")
        }
        let formatter = DateIntervalFormatter()
        formatter.dateTemplate = "jmm"
        let range = Calendar.current.isDate(start, inSameDayAs: end)
            ? formatter.string(from: start, to: end) : "\(Self.time(start)) – \(Self.time(end))"
        return range + (Self.minutes(from: now, to: start).map { " · in \($0) min" } ?? "")
    }

    /// Short enough to leave room for other apps. macOS hides menu bar items that don't fit.
    public func menuBarText(at now: Date) -> String {
        let limit = 24
        let name = title.count > limit ? title.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…" : title
        if isHappening(at: now) { return "\(name) · until \(Self.time(end))" }
        return "\(name) · " + (Self.minutes(from: now, to: start).map { "in \($0) min" } ?? Self.time(start))
    }

    private static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// Nil from an hour on, when the time says more.
    private static func minutes(from now: Date, to date: Date) -> Int? {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        return minutes < 60 ? minutes : nil
    }
}

/// What is left of today, or else the next day with events that have a set time.
public struct Agenda: Equatable, Sendable {
    public var now: Date
    /// All-day events today.
    public var allDay: [UpcomingEvent]
    /// The day `events` are on.
    public var day: Date
    /// All-day events on `day`, when it isn't today.
    public var allDayLater: [UpcomingEvent]
    public var events: [UpcomingEvent]
    /// Events that didn't fit in `events`.
    public var more: [UpcomingEvent]

    /// When an event is on several calendars, the first one in `events` is kept.
    public init(_ events: [UpcomingEvent], now: Date, limit: Int = 5) {
        self.now = now
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        // A week, so that the name of a weekday always means one day.
        let end = calendar.date(byAdding: .day, value: 7, to: today) ?? .distantFuture
        var ids: Set<String> = []
        let upcoming = events
            .filter { $0.end > now && $0.start < end && ids.insert($0.id).inserted }
            .sorted { ($0.start, $0.end, $0.title, $0.id) < ($1.start, $1.end, $1.title, $1.id) }
        func allDay(on day: Date) -> [UpcomingEvent] {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? .distantFuture
            return upcoming.filter { $0.isAllDay && $0.start < nextDay && $0.end > day }
        }
        self.allDay = allDay(on: today)

        let timed = upcoming.filter { !$0.isAllDay }
        let day = timed.first.map { max(today, calendar.startOfDay(for: $0.start)) } ?? today
        let onDay = timed.filter { max(today, calendar.startOfDay(for: $0.start)) == day }
        // A single one takes no more space than saying that there is one more.
        let count = onDay.count == limit + 1 ? limit + 1 : limit
        self.day = day
        allDayLater = day == today ? [] : allDay(on: day)
        self.events = Array(onDay.prefix(count))
        more = Array(onDay.dropFirst(count))
    }

    public var isToday: Bool { Calendar.current.isDate(day, inSameDayAs: now) }

    public var dayTitle: String {
        let calendar = Calendar.current
        if isToday { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        return day.formatted(.dateTime.weekday(.wide))
    }

    /// The event you are in, or else the next one today.
    public var menuBarEvent: UpcomingEvent? {
        guard isToday else { return nil }
        let events = events + more
        // With overlapping events, the latest one to start is the one you are most likely in.
        let current = events.last { $0.isHappening(at: now) }
        let next = events.first { $0.start > now }
        // Otherwise a long event, such as focus time, would hide every meeting during it.
        if let current, let next, next.isJoinable(at: now), next.start < current.end { return next }
        return current ?? next
    }
}

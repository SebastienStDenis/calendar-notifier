import Foundation

/// An event on a calendar that is turned on.
public struct UpcomingEvent: Equatable, Sendable, Identifiable {
    public var event: GoogleEvent
    /// The email address of the account it is on.
    public var account: String
    public var calendarID: String
    public var start: Date
    public var end: Date
    /// Whether it takes whole days, even if it has times.
    public var isAllDay: Bool
    /// The calendar's color.
    public var color: String?

    /// Leaves out canceled and declined events, which calendar apps hide.
    public init?(_ event: GoogleEvent, account: String, calendarID: String, color: String?, emails: Set<String>) {
        guard let start = event.start?.date, let end = event.end?.date, end > start,
              !event.isCancelled, event.eventType != "workingLocation", !event.isDeclined(by: emails) else { return nil }
        self.event = event
        self.account = account
        self.calendarID = calendarID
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
    public func isJoinable(at now: Date) -> Bool { start.timeIntervalSince(now) <= 300 && end > now }

    /// When it is, for its card.
    public func detail(at now: Date) -> String {
        let formatter = DateIntervalFormatter()
        formatter.dateTemplate = "jmm"
        let range = Calendar.current.isDate(start, inSameDayAs: end)
            ? formatter.string(from: start, to: end) : "\(Self.time(start)) – \(Self.time(end))"
        let note = isHappening(at: now) ? timeLeft(at: now) : countdown(at: now)
        return [range, note].compactMap { $0 }.joined(separator: " · ")
    }

    /// Short enough to leave room for other apps. macOS hides menu bar items that don't fit.
    public func menuBarText(at now: Date, showsTitle: Bool = true) -> String {
        let time = countdown(at: now) ?? (isHappening(at: now) ? "until \(Self.time(end))" : Self.time(start))
        if !showsTitle { return time.prefix(1).uppercased() + time.dropFirst() }
        let limit = 18
        if title.count <= limit { return "\(title) · \(time)" }
        return "\(title.prefix(limit - 1).trimmingCharacters(in: .whitespaces))… \(time)"
    }

    /// The minutes until it starts or ends. Nil from an hour on, when the time says more.
    private func countdown(at now: Date) -> String? {
        isHappening(at: now)
            ? Self.minutes(from: now, to: end).map { "\($0) m left" }
            : Self.minutes(from: now, to: start).map { "in \($0) m" }
    }

    /// Such as "1 h 20 m left".
    private func timeLeft(at now: Date) -> String {
        let (hours, minutes) = Self.roundedMinutes(from: now, to: end).quotientAndRemainder(dividingBy: 60)
        let parts = [hours > 0 ? "\(hours) h" : nil, minutes > 0 ? "\(minutes) m" : nil]
        return parts.compactMap { $0 }.joined(separator: " ") + " left"
    }

    private static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// Nil from an hour on.
    private static func minutes(from now: Date, to date: Date) -> Int? {
        let minutes = roundedMinutes(from: now, to: date)
        return minutes < 60 ? minutes : nil
    }

    private static func roundedMinutes(from now: Date, to date: Date) -> Int {
        Int((date.timeIntervalSince(now) / 60).rounded(.up))
    }
}

/// What is left of today, and tomorrow once no event with a set time is left today.
public struct Agenda: Equatable, Sendable {
    public var now: Date
    /// All-day events today.
    public var allDay: [UpcomingEvent]
    /// Whether `events` are today or tomorrow.
    public var isToday: Bool
    /// Empty while `events` are today.
    public var allDayTomorrow: [UpcomingEvent]
    public var events: [UpcomingEvent]
    /// Events that didn't fit in `events`.
    public var more: [UpcomingEvent]

    /// When an event is on several calendars, the first one in `events` is kept.
    public init(_ events: [UpcomingEvent], now: Date, limit: Int = 5) {
        self.now = now
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? .distantFuture
        let end = calendar.date(byAdding: .day, value: 2, to: today) ?? .distantFuture
        var ids: Set<String> = []
        let upcoming = events
            .filter { $0.end > now && $0.start < end && ids.insert($0.id).inserted }
            .sorted { ($0.start, $0.end, $0.title, $0.id) < ($1.start, $1.end, $1.title, $1.id) }
        let timed = upcoming.filter { !$0.isAllDay }
        let timedToday = timed.filter { $0.start < tomorrow }
        isToday = !timedToday.isEmpty
        allDay = upcoming.filter { $0.isAllDay && $0.start < tomorrow }
        allDayTomorrow = isToday ? [] : upcoming.filter { $0.isAllDay && $0.end > tomorrow }

        let shown = isToday ? timedToday : timed
        // A single one takes no more space than saying that there is one more.
        let count = shown.count == limit + 1 ? limit + 1 : limit
        self.events = Array(shown.prefix(count))
        more = Array(shown.dropFirst(count))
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

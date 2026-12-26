import Foundation

public enum EventTime: Codable, Equatable, Sendable {
    case allDay(String)
    case timed(Date, timeZone: String? = nil)

    private enum CodingKeys: String, CodingKey { case date, dateTime, timeZone }

    public static func == (left: EventTime, right: EventTime) -> Bool {
        left.isAllDay == right.isAllDay && left.date == right.date
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let day = try container.decodeIfPresent(String.self, forKey: .date) {
            self = .allDay(day)
        } else {
            let text = try container.decode(String.self, forKey: .dateTime)
            guard let date = ISO8601DateFormatter().date(from: text) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .dateTime, in: container, debugDescription: "Invalid date-time \(text)")
            }
            self = .timed(date, timeZone: try container.decodeIfPresent(String.self, forKey: .timeZone))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .allDay(let day): try container.encode(day, forKey: .date)
        case .timed(let date, let timeZone):
            try container.encode(ISO8601DateFormatter().string(from: date), forKey: .dateTime)
            try container.encodeIfPresent(timeZone, forKey: .timeZone)
        }
    }

    public var date: Date {
        switch self {
        case .timed(let date, _): return date
        case .allDay(let day): return Self.dayFormatter().date(from: day) ?? .distantPast
        }
    }

    public var isAllDay: Bool {
        if case .allDay = self { return true }
        return false
    }

    func advanced(by interval: TimeInterval) -> EventTime {
        switch self {
        case .timed(let date, let timeZone): return .timed(date.addingTimeInterval(interval), timeZone: timeZone)
        case .allDay:
            let days = Int((interval / 86_400).rounded())
            let shifted = Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
            return .allDay(Self.dayFormatter().string(from: shifted))
        }
    }

    /// Read in the event's own time zone, so a series keeps the same time across clock changes.
    func components(_ parts: Set<Calendar.Component>, inZoneOf other: EventTime? = nil) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        if case .timed(_, let timeZone?) = other ?? self, let zone = TimeZone(identifier: timeZone) { calendar.timeZone = zone }
        return calendar.dateComponents(parts, from: date)
    }

    private static func dayFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}

public struct Person: Codable, Equatable, Sendable {
    public var email: String?
    public var displayName: String?
    public var `self`: Bool?
    public var resource: Bool?
    public var responseStatus: String?

    var name: String { displayName ?? email ?? "Someone" }
}

public struct ConferenceData: Codable, Equatable, Sendable {
    public struct EntryPoint: Codable, Equatable, Sendable {
        public var entryPointType: String?
        public var uri: String?
    }

    public var entryPoints: [EntryPoint]?
}

public struct GoogleEvent: Codable, Equatable, Sendable {
    public var id: String
    public var status: String?
    public var eventType: String?
    public var created: String?
    public var summary: String?
    public var description: String?
    public var location: String?
    public var start: EventTime?
    public var end: EventTime?
    public var recurrence: [String]?
    public var recurringEventId: String?
    public var originalStartTime: EventTime?
    public var iCalUID: String?
    public var organizer: Person?
    public var creator: Person?
    public var attendees: [Person]?
    public var attendeesOmitted: Bool?
    public var guestsCanModify: Bool?
    public var hangoutLink: String?
    public var htmlLink: String?
    public var conferenceData: ConferenceData?

    public var isCancelled: Bool { status == "cancelled" }
    public var isSeries: Bool { recurrence != nil }
    public var title: String { summary.flatMap { $0.isEmpty ? nil : $0 } ?? "(No title)" }

    var videoLink: String? {
        conferenceData?.entryPoints?.first { $0.entryPointType == "video" }?.uri ?? hangoutLink
    }

    /// The event in Google Calendar.
    public func googleCalendarURL(account: String, calendarID: String) -> URL? {
        let link = htmlLink ?? "https://www.google.com/calendar/event?" + formEncode(["eid": linkID(calendarID: calendarID)])
        // Without the account, the browser would use the one that signed in first.
        return URL(string: link + (link.contains("?") ? "&" : "?") + formEncode(["authuser": account]))
    }

    /// Events saved by versions before 1.95 have no link, so this builds the ID that Google puts in it.
    private func linkID(calendarID: String) -> String {
        var calendar = calendarID
        for (domain, short) in ["@gmail.com": "@m", "@group.calendar.google.com": "@g"] where calendar.hasSuffix(domain) {
            calendar = calendar.dropLast(domain.count) + short
        }
        return Data("\(id) \(calendar)".utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
    }

    /// The day of the event in Google Calendar, for events that are no longer there.
    public func googleCalendarDayURL(account: String) -> URL? {
        guard let start else { return nil }
        let query = formEncode(["authuser": account])
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: start.date)
        return URL(string: "https://calendar.google.com/calendar/r/day/\(day.year!)/\(day.month!)/\(day.day!)?\(query)")
    }

    /// On a shared calendar the calendar itself is the organizer, so the creator decides.
    func isOrganized(by emails: Set<String>) -> Bool {
        guard let organizer = organizer?.email else { return false }
        if organizer.hasSuffix("@group.calendar.google.com") { return creator?.email.map(emails.contains) ?? false }
        return emails.contains(organizer)
    }

    func isInvited(_ emails: Set<String>) -> Bool {
        !isOrganized(by: emails) && (attendees ?? []).contains { emails.contains($0.email ?? "") }
    }

    /// Notion Calendar hides declined events, so there would be nothing to open.
    func isDeclined(by emails: Set<String>) -> Bool {
        let mine = (attendees ?? []).filter { emails.contains($0.email ?? "") }
        return !mine.isEmpty && mine.allSatisfy { $0.responseStatus == "declined" }
    }

    func wasCreated(after date: Date) -> Bool {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        guard let created = created.flatMap(formatter.date) else { return false }
        return created > date
    }

    func canBeEditedByGuests(besides emails: Set<String>) -> Bool {
        guestsCanModify == true && guests(besides: emails)?.isEmpty != true
    }

    /// Other people on the event, by email. Nil when Google left some of them out.
    func guests(besides emails: Set<String>) -> [String: Person]? {
        if attendeesOmitted == true { return nil }
        let people = (attendees ?? []).filter { !emails.contains($0.email ?? "") && $0.resource != true }
        return Dictionary(people.compactMap { person in person.email.map { ($0, person) } }, uniquingKeysWith: { $1 })
    }

    /// Editing "this and following" makes Google create a new series named `<original id>_R<date>`.
    var splitBaseID: String? {
        guard recurringEventId == nil, let marker = id.range(of: "_R", options: .backwards) else { return nil }
        return String(id[..<marker.lowerBound])
    }

    var duration: TimeInterval {
        guard let start, let end else { return 0 }
        let seconds = end.date.timeIntervalSince(start.date)
        return start.isAllDay ? (seconds / 86_400).rounded() * 86_400 : seconds
    }

    func hasEnded(by now: Date) -> Bool {
        if isSeries { return seriesEnd < now }
        guard let end else { return false }
        return end.date <= now
    }

    var hasFixedCount: Bool { recurrence?.contains { $0.contains("COUNT=") } ?? false }

    /// The repeat rules without their end, which Google rewrites when it splits a series.
    var openEndedRecurrence: [String] {
        (recurrence ?? []).filter { $0.hasPrefix("RRULE:") }.map { rule in
            rule.dropFirst(6).split(separator: ";")
                .filter { !$0.hasPrefix("UNTIL=") && !$0.hasPrefix("COUNT=") }
                .sorted()
                .joined(separator: ";")
        }
    }

    var seriesEnd: Date { recurrence.flatMap(Self.untilDate) ?? .distantFuture }

    /// True when the rule names no days, so the start date decides them.
    func repeatsOnStartDate(_ frequency: String) -> Bool {
        openEndedRecurrence.contains { $0.contains("FREQ=\(frequency)") && !$0.contains("BY") }
    }

    func occurrence(id: String, at start: EventTime) -> GoogleEvent {
        var copy = self
        copy.id = id
        copy.recurringEventId = self.id
        copy.recurrence = nil
        copy.htmlLink = nil
        copy.originalStartTime = start
        copy.start = start
        copy.end = start.advanced(by: duration)
        return copy
    }

    private static func untilDate(in recurrence: [String]) -> Date? {
        guard let rule = recurrence.first(where: { $0.hasPrefix("RRULE:") }),
              let part = rule.dropFirst(6).split(separator: ";").first(where: { $0.hasPrefix("UNTIL=") })
        else { return nil }
        let value = String(part.dropFirst(6))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if value.contains("T") {
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return formatter.date(from: value)
        }
        formatter.dateFormat = "yyyyMMdd"
        return formatter.date(from: value)
            .flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) }?
            .addingTimeInterval(-1)
    }
}

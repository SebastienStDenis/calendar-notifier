import Foundation

public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

public struct HTTPError: Error, LocalizedError {
    public var status: Int
    public var body: String
    public var errorDescription: String? { 
        status == 403 ? "Google did not allow access to this calendar" : "Google had a problem. Trying again in a minute."
    }
}

public struct CalendarInfo: Decodable, Sendable {
    public var id: String
    public var summary: String?
    public var summaryOverride: String?
    public var primary: Bool?
    public var backgroundColor: String?
}

public struct SavedCalendar: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var color: String?
    public var isPrimary: Bool
    public var isOn: Bool
    public var syncToken: String?
    public var lastSync: Date?
    public var events: [String: GoogleEvent] = [:]

    public init(_ info: CalendarInfo) {
        id = info.id
        name = info.summaryOverride ?? info.summary ?? info.id
        color = info.backgroundColor
        isPrimary = info.primary == true
        isOn = isPrimary
    }

    /// The next event with a set time that doesn't repeat.
    public func nextEvent(after now: Date, emails: Set<String>) -> GoogleEvent? {
        events.values
            .filter { event in
                guard case .timed(let start, _) = event.start else { return false }
                return start > now && !event.isCancelled && !event.isSeries && !event.isDeclined(by: emails)
            }
            .min { $0.start!.date < $1.start!.date }
    }

    /// Clears saved events so that turning a calendar back on doesn't report everything it missed.
    public mutating func toggle() {
        isOn.toggle()
        syncToken = nil
        lastSync = nil
        events = [:]
    }
}

public struct AccountState: Codable, Sendable {
    public var email: String
    public var calendars: [SavedCalendar] = []

    public init(email: String) { self.email = email }

    public mutating func update(with list: [CalendarInfo]) {
        calendars = list
            .map { info in
                var calendar = SavedCalendar(info)
                if let saved = calendars.first(where: { $0.id == info.id }) {
                    calendar.isOn = saved.isOn
                    calendar.syncToken = saved.syncToken
                    calendar.lastSync = saved.lastSync
                    calendar.events = saved.events
                }
                return calendar
            }
            .sorted { ($0.isPrimary ? 0 : 1, $0.name) < ($1.isPrimary ? 0 : 1, $1.name) }
    }
}

public struct CalendarSync: Sendable {
    private struct Page<Item: Decodable>: Decodable {
        var items: [Item]?
        var nextPageToken: String?
        var nextSyncToken: String?
    }

    private struct DirectorySearch: Decodable {
        struct Entry: Decodable {
            struct Name: Decodable { var displayName: String? }
            struct Email: Decodable { var value: String? }
            var names: [Name]?
            var emailAddresses: [Email]?
        }
        var people: [Entry]?
    }

    private let transport: Transport

    public init(transport: @escaping Transport) { self.transport = transport }

    /// The first run records a baseline and reports nothing.
    public func run(
        _ calendar: inout SavedCalendar, emails: Set<String>, enabled: Set<NotificationType>, accessToken: String, now: Date
    ) async throws -> [Change] {
        let isBaseline = calendar.syncToken == nil
        var saved = calendar.events
        var result: (items: [GoogleEvent], syncToken: String?)
        do {
            result = try await fetch(
                calendar.id, syncToken: calendar.syncToken, accessToken: accessToken, now: now)
        } catch let error as HTTPError where error.status == 410 {
            result = try await fetch(calendar.id, syncToken: nil, accessToken: accessToken, now: now)
            result.items += Self.deletedEvents(in: calendar.events, missingFrom: result.items, now: now)
            saved = [:]
        }
        let changes = isBaseline ? [] : ChangeDetector.changes(
            in: result.items, since: calendar.events, lastSync: calendar.lastSync, emails: emails, enabled: enabled, now: now)
        for item in result.items { saved[item.id] = item }
        calendar.events = saved.filter { $0.value.isSeries || !$0.value.hasEnded(by: now) }
        calendar.syncToken = result.syncToken
        calendar.lastSync = now
        return changes
    }

    /// Leaves out calendars that only share free or busy times.
    public func calendars(accessToken: String) async throws -> [CalendarInfo] {
        var query = ["maxResults": "250", "minAccessRole": "reader"]
        var items: [CalendarInfo] = []
        while true {
            let page: Page<CalendarInfo> = try await get(
                "https://www.googleapis.com/calendar/v3/users/me/calendarList", query: query, accessToken: accessToken)
            items += page.items ?? []
            guard let next = page.nextPageToken else { return items }
            query["pageToken"] = next
        }
    }

    public func nextOccurrence(
        of seriesID: String, in calendarID: String, accessToken: String, now: Date
    ) async throws -> GoogleEvent? {
        let page: Page<GoogleEvent> = try await get(
            "\(eventsURL(calendarID))/\(percentEncode(seriesID))/instances",
            query: ["timeMin": ISO8601DateFormatter().string(from: now), "maxResults": "25"],
            accessToken: accessToken)
        return (page.items ?? [])
            .filter { $0.start != nil }
            .min { $0.start!.date < $1.start!.date }
    }

    /// Events happening now or before the end of tomorrow, with repeats listed one by one.
    public func upcoming(in calendarID: String, accessToken: String, now: Date) async throws -> [GoogleEvent] {
        try await occurrences(in: calendarID, days: 2, accessToken: accessToken, now: now)
    }

    /// Out of office events happening now or in the next month, with repeats listed one by one.
    public func outOfOffice(in calendarID: String, accessToken: String, now: Date) async throws -> [OutOfOffice] {
        try await occurrences(in: calendarID, days: 31, eventType: "outOfOffice", accessToken: accessToken, now: now)
            .compactMap { event in
                guard let start = event.start?.date, let end = event.end?.date else { return nil }
                return OutOfOffice(start: start, end: end)
            }
    }

    private func occurrences(
        in calendarID: String, days: Double, eventType: String? = nil, accessToken: String, now: Date
    ) async throws -> [GoogleEvent] {
        var query = [
            "singleEvents": "true", "maxResults": "250",
            "timeMin": ISO8601DateFormatter().string(from: now),
            "timeMax": ISO8601DateFormatter().string(from: now.addingTimeInterval(days * 86_400)),
        ]
        query["eventTypes"] = eventType
        var events: [GoogleEvent] = []
        while true {
            let page: Page<GoogleEvent> = try await get(eventsURL(calendarID), query: query, accessToken: accessToken)
            events += page.items ?? []
            guard let next = page.nextPageToken else { return events }
            query["pageToken"] = next
        }
    }

    /// The name of someone in the account's company directory.
    public func directoryName(for email: String, accessToken: String) async throws -> String? {
        let search: DirectorySearch = try await get(
            "https://people.googleapis.com/v1/people:searchDirectoryPeople",
            query: ["query": email, "readMask": "names,emailAddresses", "sources": "DIRECTORY_SOURCE_TYPE_DOMAIN_PROFILE"],
            accessToken: accessToken, timeout: 5)
        let match = search.people?.first { person in
            (person.emailAddresses ?? []).contains { $0.value?.lowercased() == email.lowercased() }
        }
        return match?.names?.first?.displayName
    }

    /// A full sync can leave out events that were deleted long ago. A series with a fixed
    /// number of repeats is skipped because it may be missing only because it finished.
    private static func deletedEvents(
        in saved: [String: GoogleEvent], missingFrom items: [GoogleEvent], now: Date
    ) -> [GoogleEvent] {
        let ids = Set(items.map(\.id))
        return saved.values
            .filter { !ids.contains($0.id) && !$0.hasFixedCount && !$0.hasEnded(by: now) }
            .map { event in
                var deleted = event
                deleted.status = "cancelled"
                return deleted
            }
    }

    private func eventsURL(_ calendarID: String) -> String {
        "https://www.googleapis.com/calendar/v3/calendars/\(percentEncode(calendarID))/events"
    }

    private func fetch(
        _ calendarID: String, syncToken: String?, accessToken: String, now: Date
    ) async throws -> (items: [GoogleEvent], syncToken: String?) {
        var query = ["maxResults": "2500", "showDeleted": "true"]
        if let syncToken {
            query["syncToken"] = syncToken
        } else {
            query["timeMin"] = ISO8601DateFormatter().string(from: now)
        }
        var items: [GoogleEvent] = []
        while true {
            let page: Page<GoogleEvent> = try await get(eventsURL(calendarID), query: query, accessToken: accessToken)
            items += page.items ?? []
            guard let next = page.nextPageToken else { return (items, page.nextSyncToken) }
            query["pageToken"] = next
        }
    }

    private func get<Response: Decodable>(
        _ url: String, query: [String: String], accessToken: String, timeout: TimeInterval = 60
    ) async throws -> Response {
        var request = URLRequest(url: URL(string: url + "?" + formEncode(query))!, timeoutInterval: timeout)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await transport(request)
        guard status == 200 else { throw HTTPError(status: status, body: String(decoding: data, as: UTF8.self)) }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}

func percentEncode(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
}

func formEncode(_ values: [String: String]) -> String {
    values.map { "\($0)=\(percentEncode($1))" }.sorted().joined(separator: "&")
}

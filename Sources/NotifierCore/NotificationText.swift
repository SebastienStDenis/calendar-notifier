import Foundation

public struct NotificationText: Equatable, Sendable {
    public var title: String
    public var subtitle: String
    public var body: String
    /// Who `subtitle` names. This is an email address if Google left the name out of the event.
    public private(set) var person: String?

    /// `occurrence` is the next upcoming instance when the change concerns a whole series.
    public init(change: Change, occurrence: GoogleEvent? = nil, emails: Set<String>) {
        let event = change.event
        title = event.title

        switch change.kind {
        case .added:
            if event.isInvited(emails), let organizer = event.organizer {
                person = organizer.name
                subtitle = "Invitation from \(organizer.name)"
            } else {
                subtitle = "New event"
            }
        case .updated(let differences):
            if case .reply(let reply) = differences.first { person = reply.name }
            subtitle = Self.describe(differences, location: event.location ?? "")
        case .cancelled: subtitle = "Canceled"
        }

        if event.isSeries {
            body = occurrence.map { Self.timeRange(from: $0.start, to: $0.end) } ?? "Repeating event"
        } else {
            body = Self.timeRange(from: event.start, to: event.end)
        }
    }

    private static func describe(_ differences: [Change.Difference], location: String) -> String {
        if case .reply(let reply) = differences.first { return describe(reply) }
        if differences.contains(.location), !differences.contains(.date), !differences.contains(.time) {
            if location.isEmpty { return "Location removed" }
            return location.contains("http") ? "Location changed" : "Location changed to \(location)"
        }
        let names = differences.compactMap { difference -> String? in
            switch difference {
            case .date: "date"
            case .time: "time"
            case .location: "location"
            default: nil
            }
        }
        if !names.isEmpty {
            let list = names.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            return "\(list.prefix(1).uppercased())\(list.dropFirst()) changed"
        }
        if differences.contains(.title) { return "Title changed" }
        if differences.contains(.recurrence) { return "Repeat frequency or end date changed" }
        return differences.contains(.videoLink) ? "Video call updated" : "Details changed"
    }

    private static func describe(_ reply: Change.Reply) -> String {
        switch reply.status {
        case "accepted": return "\(reply.name) accepted"
        case "declined": return "\(reply.name) declined"
        default: return "\(reply.name) tentatively accepted"
        }
    }

    static func timeRange(from start: EventTime?, to end: EventTime?) -> String {
        guard let start else { return "" }
        let formatter = DateIntervalFormatter()
        formatter.dateTemplate = start.isAllDay ? "EEEMMMd" : "EEEMMMdjmm"
        var last = end?.date ?? start.date
        if start.isAllDay {
            last = Calendar.current.date(byAdding: .day, value: -1, to: last) ?? last
        }
        return formatter.string(from: start.date, to: max(start.date, last))
    }
}

import Foundation

public struct NotificationText: Equatable, Sendable {
    public var title: String
    public var subtitle: String
    public var body: String

    /// `occurrence` is the next upcoming instance when the change concerns a whole series.
    public init(change: Change, occurrence: GoogleEvent? = nil, emails: Set<String>) {
        let event = change.event

        switch change.kind {
        case .added: title = "New: \(event.title)"
        case .updated(let differences):
            let onlyReplies = differences.allSatisfy { $0.type == .replies }
            title = onlyReplies ? "Reply: \(event.title)" : "Changed: \(event.title)"
        case .cancelled: title = "Cancelled: \(event.title)"
        }

        if event.isSeries {
            subtitle = occurrence.map { "Repeats, next \(Self.timeRange(from: $0.start, to: $0.end))" } ?? "Repeating event"
        } else {
            subtitle = Self.timeRange(from: event.start, to: event.end)
        }

        var lines: [String] = []
        if case .updated(let differences) = change.kind {
            lines = differences.map { Self.describe($0, isSeries: event.isSeries) }
        } else {
            if let location = event.location, !location.isEmpty { lines.append(location) }
            if !event.isOrganized(by: emails), let organizer = event.organizer?.displayName ?? event.organizer?.email {
                lines.append("Organizer: \(organizer)")
            }
        }
        body = lines.joined(separator: "\n")
    }

    private static func describe(_ difference: Change.Difference, isSeries: Bool) -> String {
        switch difference {
        case .title(let old): return "Old title: \(old)"
        case .time(let start, let end): return isSeries ? "New time" : "Was \(timeRange(from: start, to: end))"
        case .location(let new): return new.flatMap { $0.isEmpty ? nil : "Location: \($0)" } ?? "Location removed"
        case .videoLink: return "Video link changed"
        case .description: return "Description changed"
        case .guests(let added, let removed):
            return [("Added", added), ("Removed", removed)]
                .filter { !$0.1.isEmpty }
                .map { "\($0.0): \($0.1.joined(separator: ", "))" }
                .joined(separator: "\n")
        case .replies(let replies): return replies.map(Self.describe).joined(separator: "\n")
        case .recurrence: return "Repeat schedule changed"
        }
    }

    private static func describe(_ reply: Change.Reply) -> String {
        switch reply.status {
        case "accepted": return "\(reply.name) said yes"
        case "declined": return "\(reply.name) said no"
        default: return "\(reply.name) said maybe"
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

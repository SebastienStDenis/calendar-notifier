import Foundation

public enum NotionCalendarLink {
    public static func url(for event: GoogleEvent, accountEmail: String) -> URL? {
        guard let uid = event.iCalUID, let start = event.start, let end = event.end else { return nil }
        return URL(string: "cron://showEvent?" + formEncode([
            "accountEmail": accountEmail,
            "iCalUID": uid,
            "startDate": text(for: start),
            "endDate": text(for: end),
            "title": event.title,
            "ref": "local.calendar-notifier",
        ]))
    }

    private static func text(for time: EventTime) -> String {
        switch time {
        case .allDay(let day): return day
        case .timed(let date, _):
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.string(from: date)
        }
    }
}

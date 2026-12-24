import Foundation

public struct NotionCalendarLink {
    /// Notion Calendar does nothing when a link leads to the address it is already on. `cron://showEvent`
    /// always leads to the same address for an event, so this uses the event page with a new id each time.
    public let url: URL
    /// When its Dock icon is hidden, Notion Calendar restarts to open a link and only remembers the event
    /// from `cron://showEvent`.
    public let urlWhenHidden: URL

    public init?(event: GoogleEvent, id: UUID = UUID()) {
        guard let uid = event.iCalUID, let start = event.start.map(Self.text),
              let url = URL(string: "cron://event/\(percentEncode(uid))?"
                  + formEncode(["type": "uid", "startTime": start, "id": id.uuidString])),
              let urlWhenHidden = URL(string: "cron://showEvent?" + formEncode(["iCalUID": uid, "startDate": start]))
        else { return nil }
        self.url = url
        self.urlWhenHidden = urlWhenHidden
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

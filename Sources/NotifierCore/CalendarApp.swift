/// Where an event opens when it is clicked in the menu or in a notification.
public enum CalendarApp: String, CaseIterable, Sendable {
    case google, notion

    public var label: String {
        switch self {
        case .google: "Google Calendar"
        case .notion: "Notion Calendar"
        }
    }
}

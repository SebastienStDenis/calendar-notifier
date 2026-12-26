/// Where an event opens when its notification is clicked.
public enum CalendarApp: String, CaseIterable, Sendable {
    case notion, google, apple

    public var label: String {
        switch self {
        case .notion: "Notion Calendar"
        case .google: "Google Calendar"
        case .apple: "macOS Calendar"
        }
    }
}
